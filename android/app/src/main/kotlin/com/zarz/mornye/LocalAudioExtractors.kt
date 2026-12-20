@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.DiscardingTrackOutput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.ForwardingExtractor
import androidx.media3.extractor.ForwardingExtractorOutput
import androidx.media3.extractor.ForwardingSeekMap
import androidx.media3.extractor.IndexSeekMap
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.ts.Ac3Extractor
import androidx.media3.extractor.ts.Ac4Extractor

/** Keep media3's sniffing order, including for extensionless SAF descriptors. */
internal class LocalAudioExtractors : ExtractorsFactory {
    // Some downloads carry one sidx per fragment. A partial index clamps
    // seeks to the fragments already read. Only scan ahead on local media.
    private val delegate = DefaultExtractorsFactory()
        .setConstantBitrateSeekingEnabled(true)
        .setFragmentedMp4ExtractorFlags(FragmentedMp4Extractor.FLAG_MERGE_FRAGMENTED_SIDX)

    override fun createExtractors(): Array<Extractor> = createExtractors(Uri.EMPTY, emptyMap())

    override fun createExtractors(uri: Uri, responseHeaders: Map<String, List<String>>): Array<Extractor> =
        delegate.createExtractors(uri, responseHeaders).apply {
            for (i in indices) {
                when (val extractor = this[i]) {
                    is Ac3Extractor, is Ac4Extractor, is FragmentedMp4Extractor ->
                        this[i] = LocalDolbyExtractor(extractor)
                }
            }
        }
}

/**
 * Raw Dolby streams and fragmented MP4s without a seek table report an
 * unseekable map. That makes media3 replace even an in-buffer seek with
 * time zero. Index raw frames as they arrive. For unindexed fragments,
 * start at the first fragment and skip compressed packets up to the target.
 */
private class LocalDolbyExtractor(extractor: Extractor) : ForwardingExtractor(extractor) {
    private val raw = extractor is Ac3Extractor || extractor is Ac4Extractor
    private val audioTracks = mutableListOf<AudioPackets>()
    private var fallback = false
    private var frames: IndexSeekMap? = null
    private var baseUs = 0L
    private var bufferStart = 0L

    override fun init(output: ExtractorOutput) {
        super.init(object : ForwardingExtractorOutput(output) {
            override fun track(id: Int, type: Int): TrackOutput {
                val track = super.track(id, type)
                if (type != C.TRACK_TYPE_AUDIO) return track
                return AudioPackets(track).also { audioTracks.add(it) }
            }

            override fun seekMap(seekMap: SeekMap) {
                fallback = !seekMap.isSeekable && audioTracks.any { it.dolby }
                if (!fallback) return super.seekMap(seekMap)
                val start = seekMap.getSeekPoints(0).first
                val index = IndexSeekMap(
                    longArrayOf(start.position), longArrayOf(start.timeUs), seekMap.durationUs,
                )
                if (raw) frames = index
                // The playback thread reads the table while the loader extends it.
                super.seekMap(object : ForwardingSeekMap(index) {
                    override fun getSeekPoints(timeUs: Long) = synchronized(index) { index.getSeekPoints(timeUs) }
                })
            }
        })
    }

    override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int {
        if (raw) bufferStart = input.position
        return super.read(input, seekPosition)
    }

    override fun seek(position: Long, timeUs: Long) {
        // The raw readers restart timestamps at zero on every seek.
        baseUs = frames?.getTimeUs(position) ?: 0L
        for (track in audioTracks) track.seek(if (fallback) timeUs else 0L)
        super.seek(position, timeUs)
    }

    private inner class AudioPackets(private val output: TrackOutput) : TrackOutput {
        private val discard = DiscardingTrackOutput()
        private var sink = output
        private var packetEnd = 0L
        private var targetUs = 0L
        var dolby = raw
            private set

        fun seek(timeUs: Long) {
            targetUs = if (dolby) timeUs else 0L
            sink = output
        }

        override fun durationUs(durationUs: Long) = output.durationUs(durationUs)

        override fun format(format: Format) {
            when (format.sampleMimeType) {
                MimeTypes.AUDIO_AC3, MimeTypes.AUDIO_E_AC3,
                MimeTypes.AUDIO_E_AC3_JOC, MimeTypes.AUDIO_AC4 -> dolby = true
            }
            output.format(format)
        }

        override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int) =
            sink.sampleData(input, length, allowEndOfInput, sampleDataPart)

        override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
            sink.sampleData(data, length, sampleDataPart)
            // Both raw extractors fill one buffer per read. The last part of
            // a frame ends at this cursor even if it spans several reads.
            if (raw) packetEnd = bufferStart + data.position
        }

        override fun sampleMetadata(
            timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?,
        ) {
            val timestamp = baseUs + timeUs
            frames?.let { index ->
                if (!index.isTimeUsInIndex(timestamp, INDEX_INTERVAL_US)) {
                    synchronized(index) { index.addSeekPoint(timestamp, packetEnd - size - offset) }
                }
            }
            // Media3 passes early AC-4 packets to the decoder. Skip them
            // here, including their payloads on long scans. Timestamps arrive
            // after the payload, so retain data a few frames before the target.
            if (targetUs > 0 && timestamp < targetUs) {
                sink = if (targetUs - timestamp > KEEP_PAYLOAD_US) discard else output
                return
            }
            targetUs = 0L
            if (sink === discard) {
                sink = output
                return
            }
            output.sampleMetadata(timestamp, flags, size, offset, cryptoData)
        }
    }

    private companion object {
        const val INDEX_INTERVAL_US = 250_000L
        const val KEEP_PAYLOAD_US = 100_000L
    }
}
