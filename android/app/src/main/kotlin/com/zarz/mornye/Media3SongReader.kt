@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import android.content.Context
import android.os.Handler
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.AuxEffectInfo
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.source.MediaSource
import com.mornye.backend.SongParts
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CancellationException
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.roundToLong

/** The song of one playlist item, for its [SongMixer]. */
internal class Media3MixerSource(
    private val context: Context,
    /** Of the looper that owns the players. */
    private val handler: Handler,
    private val compatibility: Boolean,
    private val media: () -> MediaSource,
) : SongMixerSource {
    override fun read(fromMs: Long, neededMs: Long): PartsReader {
        val tuning = Media3Tuning().also { it.compatibility = compatibility }
        return Media3SongReader(context, handler, tuning, media, fromMs, neededMs)
    }

    override fun engine(model: String, sampleRate: Int): SongPartsEngine = SongPartsModel.open(model, sampleRate)
}

/**
 * Keeps the model in the memory from one song to the next, for as long as
 * any player wants it: it stays only while an object made from it lives.
 */
internal object SongPartsModel {
    private val holders = HashSet<Any>()
    private var kept: SongParts? = null

    @Synchronized
    fun hold(owner: Any) {
        holders.add(owner)
    }

    @Synchronized
    fun release(owner: Any) {
        holders.remove(owner)
        if (holders.isEmpty()) keep(null)
    }

    fun open(model: String, sampleRate: Int): SongPartsEngine = Engine(SongParts.open(model, sampleRate.toUInt()))

    @Synchronized
    private fun keep(parts: SongParts?) {
        kept?.close()
        kept = null
        if (holders.isEmpty()) parts?.close() else kept = parts
    }

    private class Engine(private val parts: SongParts) : SongPartsEngine {
        @Volatile private var closed = false

        override fun push(frames: ByteArray) = parts.push(frames)
        override fun end() = parts.end()
        override val fed get() = parts.isFed()
        override fun next(hurry: Boolean): ByteArray? = parts.next(hurry)

        /** From any thread, also while [close] runs. */
        override fun stop() {
            if (!closed) runCatching { parts.stop() }
        }

        override fun close() {
            if (closed) return
            stop()
            closed = true
            keep(parts)
        }
    }
}

/**
 * Reads a song with a second media3 player that has no output. The decoders,
 * the extractors and the way they seek are those of the player that is
 * heard, so both hand out the same samples at the same times.
 */
internal class Media3SongReader(
    context: Context,
    private val handler: Handler,
    tuning: Media3Tuning,
    media: () -> MediaSource,
    fromMs: Long,
    neededMs: Long,
) : PartsReader {
    /** An MP3 frame builds on a few before it, so these are decoded as well. */
    private val neededUs = (neededMs - 200) * 1000

    private val spare = ArrayBlockingQueue<SongBlock>(BLOCKS).apply { repeat(BLOCKS) { add(SongBlock(FRAMES)) } }
    private val filled = LinkedBlockingQueue<SongBlock>()
    private val ending = SongBlock(0)

    @Volatile private var closed = false
    @Volatile private var error: Exception? = null
    @Volatile override var sampleRate = 0
        private set
    @Volatile override var channels = 0
        private set
    @Volatile override var exact = true
        private set

    /** Whether [exact] was looked up: no block leaves before. */
    @Volatile private var described = false

    /** The owner's looper only. */
    private var exo: ExoPlayer? = null

    init {
        handler.post {
            if (closed) return@post
            try {
                exo = open(context, tuning, media(), fromMs)
            } catch (failure: Exception) {
                fail(failure)
            }
        }
    }

    private fun open(context: Context, tuning: Media3Tuning, media: MediaSource, fromMs: Long): ExoPlayer {
        val player = ExoPlayer.Builder(context, media3SilentRenderers(context, tuning) { Capture() })
            .setLooper(handler.looper)
            .setHandleAudioBecomingNoisy(false)
            .setWakeMode(C.WAKE_MODE_NONE)
            .build()
        player.addListener(object : Player.Listener {
            override fun onPlayerError(error: PlaybackException) = fail(error)

            override fun onPlaybackStateChanged(playbackState: Int) {
                // A live stream has no end to read ahead to.
                if (playbackState == Player.STATE_READY && !player.isCurrentMediaItemSeekable) {
                    fail(IOException("The source cannot be read twice"))
                }
            }
        })
        player.addAnalyticsListener(object : AnalyticsListener {
            override fun onAudioInputFormatChanged(
                eventTime: AnalyticsListener.EventTime,
                format: Format,
                decoderReuseEvaluation: DecoderReuseEvaluation?,
            ) {
                exact = exactTimes(format.containerMimeType, format.sampleMimeType)
                described = true
            }
        })
        player.setMediaSource(media, fromMs)
        player.playWhenReady = true
        player.prepare()
        return player
    }

    private fun fail(failure: Exception) {
        if (error == null) error = failure
        if (!closed) Log.w(TAG, "Cannot read ahead (${Media3Errors.diagnostic(failure)})")
    }

    override fun next(): SongBlock? {
        while (true) {
            if (closed) throw CancellationException()
            val block = filled.poll(50, TimeUnit.MILLISECONDS)
            if (block === ending) return null
            if (block != null) return block
            error?.let { throw it }
        }
    }

    override fun recycle(block: SongBlock) {
        spare.offer(block)
    }

    override fun pause(paused: Boolean) {
        handler.post { exo?.playWhenReady = !paused }
    }

    override fun close() {
        if (closed) return
        closed = true
        handler.post {
            exo?.release()
            exo = null
        }
    }

    /** Takes the decoded samples as fast as the worker has use for them. */
    private inner class Capture : AudioSink, Media3SkippingSink {
        private var encoding: PcmEncoding? = null
        private var offsetUs = 0L
        private var positionUs = AudioSink.CURRENT_POSITION_NOT_SET
        private var parameters = PlaybackParameters.DEFAULT
        private var attributes = AudioAttributes.DEFAULT
        private var skipSilence = false
        private var samples = FloatArray(0)
        private var block: SongBlock? = null
        private var ended = false

        /** The place of the next frame, below 0 before the first. */
        private var place = -1L

        override fun setListener(listener: AudioSink.Listener) = Unit
        override fun supportsFormat(format: Format) = getFormatSupport(format) != AudioSink.SINK_FORMAT_UNSUPPORTED

        override fun getFormatSupport(format: Format): Int =
            if (format.sampleMimeType == MimeTypes.AUDIO_RAW && pcmEncoding(format.pcmEncoding) != null) {
                AudioSink.SINK_FORMAT_SUPPORTED_DIRECTLY
            } else {
                AudioSink.SINK_FORMAT_UNSUPPORTED
            }

        override fun configure(config: AudioSink.AudioSinkConfig) {
            val format = config.format
            if (sampleRate != 0 && (sampleRate != format.sampleRate || channels != format.channelCount)) {
                fail(IOException("The format changes within the song"))
                return
            }
            if (format.channelCount !in 1..2) {
                fail(IOException("The song has ${format.channelCount} channels"))
                return
            }
            encoding = pcmEncoding(format.pcmEncoding)
            sampleRate = format.sampleRate
            channels = format.channelCount
        }

        override fun setOutputStreamOffsetUs(outputStreamOffsetUs: Long) {
            offsetUs = outputStreamOffsetUs
        }

        override fun skips(timeUs: Long, streamOffsetUs: Long): Boolean {
            if (place >= 0 || timeUs - streamOffsetUs >= neededUs) return false
            // media3 loads only a while ahead of the position it is told.
            positionUs = timeUs
            return true
        }

        override fun handleBuffer(
            buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int,
        ): Boolean {
            val read = encoding ?: return false
            if (closed || error != null || !described) return false
            val channelCount = channels
            if (place < 0) place = SongClock.frame(presentationTimeUs - offsetUs, sampleRate)
            while (buffer.hasRemaining()) {
                val into = block ?: spare.poll()?.also {
                    it.place = place
                    it.frames = 0
                    it.data.clear()
                    block = it
                } ?: return false
                val width = read.bytes * channelCount
                val count = minOf(buffer.remaining() / width, into.capacity - into.frames)
                if (count == 0) {
                    buffer.position(buffer.limit())
                    break
                }
                if (samples.size < count * channelCount) samples = FloatArray(count * channelCount)
                read.read(buffer, samples, count * channelCount)
                buffer.position(buffer.position() + count * width)
                for (frame in 0 until count) {
                    into.data.putFloat(samples[frame * channelCount])
                    into.data.putFloat(samples[frame * channelCount + channelCount - 1])
                }
                into.frames += count
                place += count
                if (into.frames == into.capacity) hand()
            }
            positionUs = presentationTimeUs
            return true
        }

        private fun hand() {
            block?.let { if (it.frames > 0) filled.add(it) else spare.offer(it) }
            block = null
        }

        override fun playToEndOfStream() {
            if (ended) return
            ended = true
            hand()
            filled.add(ending)
        }

        override fun isEnded() = ended
        override fun hasPendingData() = !ended && positionUs != AudioSink.CURRENT_POSITION_NOT_SET
        override fun getCurrentPositionUs(sourceEnded: Boolean) = positionUs
        override fun getAudioTrackBufferSizeUs() = C.TIME_UNSET
        override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
            parameters = playbackParameters
        }

        override fun getPlaybackParameters(): PlaybackParameters = parameters
        override fun setSkipSilenceEnabled(skipSilenceEnabled: Boolean) {
            skipSilence = skipSilenceEnabled
        }

        override fun getSkipSilenceEnabled() = skipSilence
        override fun setAudioAttributes(audioAttributes: AudioAttributes) {
            attributes = audioAttributes
        }

        override fun getAudioAttributes(): AudioAttributes = attributes
        override fun play() = Unit
        override fun pause() = Unit
        override fun handleDiscontinuity() = Unit
        override fun setAudioSessionId(audioSessionId: Int) = Unit
        override fun setAuxEffectInfo(auxEffectInfo: AuxEffectInfo) = Unit
        override fun enableTunnelingV21() = Unit
        override fun disableTunneling() = Unit
        override fun setVolume(volume: Float) = Unit
        override fun flush() = Unit
        override fun reset() = Unit
    }

    companion object {
        private const val TAG = "Media3"
        private const val FRAMES = 4096

        /** About 4 s of a song ahead of the engine. */
        private const val BLOCKS = 40

        /**
         * MP3 and raw AAC without an index: media3 estimates the time it
         * lands at after a seek, so it depends on where reading began.
         */
        fun exactTimes(container: String?, sample: String?): Boolean =
            sample?.startsWith("audio/mpeg") != true &&
                container != MimeTypes.AUDIO_MPEG && container != MimeTypes.AUDIO_AAC &&
                sample != MimeTypes.AUDIO_AMR_NB && sample != MimeTypes.AUDIO_AMR_WB
    }
}

/** The media3 PCM encodings a mixer can read, null for any other. */
internal fun pcmEncoding(encoding: Int): PcmEncoding? = when (encoding) {
    C.ENCODING_PCM_16BIT -> PcmEncoding.PCM_16
    C.ENCODING_PCM_24BIT -> PcmEncoding.PCM_24
    C.ENCODING_PCM_32BIT -> PcmEncoding.PCM_32
    C.ENCODING_PCM_FLOAT -> PcmEncoding.FLOAT
    else -> null
}

/**
 * Counts the frames a player hands out. Times only place the first block
 * after a start or a jump: later ones are rounded by some containers.
 */
internal class SongClock {
    private var next = NONE

    /** Whether [locate] found a new place rather than the end of the last block. */
    var jumped = false
        private set

    fun locate(timeUs: Long, rate: Int): Long {
        val told = frame(timeUs, rate)
        jumped = next == NONE
        return if (jumped || abs(told - next) > rate / 10) told else next
    }

    fun played(position: Long, frames: Int) {
        next = position + frames
    }

    fun reset() {
        next = NONE
    }

    companion object {
        private const val NONE = Long.MIN_VALUE

        fun frame(timeUs: Long, rate: Int): Long = (timeUs * rate / 1e6).roundToLong()
    }
}
