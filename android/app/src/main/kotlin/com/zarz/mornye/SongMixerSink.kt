@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap

/** The mixers of one player by media ID, for its sinks on the playback thread. */
internal class SongMixers {
    val byItem = ConcurrentHashMap<String, SongMixer>()

    /** Whether the parts are asked for: PCM and a short output buffer are needed. */
    @Volatile var wanted = false

    /** The item that plays, or will once it can. */
    @Volatile var playing: String? = null
}

/**
 * Lets the [SongMixer] of each song at its PCM before anything else changes
 * it: the equalizer, silence skipping, speed and pitch come after. While no
 * song has a mixer every call goes straight through.
 */
internal class SongMixerSink(
    sink: AudioSink,
    private val mixers: SongMixers,
) : ForwardingAudioSink(sink) {
    private var config: AudioSink.AudioSinkConfig? = null
    private var shortBuffer = false
    private var item: String? = null
    private var encoding: PcmEncoding? = null
    private var rate = 0
    private var channels = 0
    private var offsetUs = 0L

    private val clock = SongClock()

    /** Output starts anew, where a wait for the parts is not a gap in the sound. */
    private var fresh = true
    private var source: ByteBuffer? = null
    private var mixed = false
    private var owned = ByteBuffer.allocateDirect(0)

    /** A mixer takes PCM only. More channels stay with a receiver that decodes them. */
    override fun getFormatSupport(format: Format): Int =
        if (mixers.wanted && format.sampleMimeType != MimeTypes.AUDIO_RAW && format.channelCount <= 2) {
            AudioSink.SINK_FORMAT_UNSUPPORTED
        } else {
            super.getFormatSupport(format)
        }

    override fun supportsFormat(format: Format) =
        getFormatSupport(format) != AudioSink.SINK_FORMAT_UNSUPPORTED && super.supportsFormat(format)

    override fun configure(config: AudioSink.AudioSinkConfig) {
        this.config = config
        shortBuffer = mixers.wanted
        val format = config.format
        encoding = if (format.sampleMimeType == MimeTypes.AUDIO_RAW) pcmEncoding(format.pcmEncoding) else null
        rate = format.sampleRate
        channels = format.channelCount
        item = mediaId(config) ?: item
        clock.reset()
        super.configure(config)
    }

    private fun mediaId(config: AudioSink.AudioSinkConfig): String? {
        val timeline = config.timeline
        val index = config.mediaPeriodId?.let { timeline.getIndexOfPeriod(it.periodUid) } ?: return null
        if (index == C.INDEX_UNSET) return null
        val window = timeline.getPeriod(index, Timeline.Period()).windowIndex
        return timeline.getWindow(window, Timeline.Window()).mediaItem.mediaId
    }

    override fun setOutputStreamOffsetUs(outputStreamOffsetUs: Long) {
        offsetUs = outputStreamOffsetUs
        clock.reset()
        super.setOutputStreamOffsetUs(outputStreamOffsetUs)
    }

    override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
        if (source !== buffer) {
            if (!take(buffer, presentationTimeUs)) return false
            source = buffer
        }
        var done = false
        try {
            done = super.handleBuffer(if (mixed) owned else buffer, presentationTimeUs, encodedAccessUnitCount)
            return done
        } finally {
            if (mixed) buffer.position(buffer.limit() - owned.remaining())
            if (done) source = null
        }
    }

    /** False to be asked again: the parts are on their way. */
    private fun take(buffer: ByteBuffer, timeUs: Long): Boolean {
        mixed = false
        val mixer = item?.let(mixers.byItem::get)
        val pcm = encoding
        if (mixer == null || pcm == null) {
            fresh = false
            clock.reset()
            return true
        }
        val position = clock.locate(timeUs - offsetUs, rate)
        if (!mixer.admits(position, rate, channels, fresh)) return false
        if (owned.capacity() < buffer.remaining()) owned = ByteBuffer.allocateDirect(buffer.remaining())
        owned.clear()
        owned.order(buffer.order())
        mixed = mixer.mix(buffer, owned, pcm, position, rate, channels, clock.jumped)
        owned.flip()
        clock.played(position, buffer.remaining() / (pcm.bytes * channels))
        fresh = false
        return true
    }

    override fun flush() {
        forget()
        // The size of the output's buffer is chosen with its format. Take the
        // chance to change it, without trimming the start of the song again.
        val current = config
        if (current != null && shortBuffer != mixers.wanted) {
            shortBuffer = mixers.wanted
            super.configure(
                AudioSink.AudioSinkConfig.Builder(current.format.buildUpon().setEncoderDelay(0).build())
                    .setPreferredBufferSizeOverride(current.preferredBufferSizeOverride)
                    .setOutputChannelMapping(current.outputChannelMapping)
                    .setTimeline(current.timeline)
                    .setMediaPeriodId(current.mediaPeriodId)
                    .build(),
            )
        }
        super.flush()
    }

    override fun reset() {
        forget()
        config = null
        super.reset()
    }

    private fun forget() {
        source = null
        mixed = false
        fresh = true
        clock.reset()
    }
}
