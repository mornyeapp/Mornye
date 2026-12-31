@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.TrackSelectionParameters.AudioOffloadPreferences
import androidx.media3.common.util.UnstableApi
import androidx.media3.decoder.DecoderInputBuffer
import androidx.media3.decoder.ffmpeg.FfmpegAudioRenderer
import androidx.media3.decoder.ffmpeg.FfmpegLibrary
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.RenderersFactory
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioRendererEventListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.audio.MediaCodecAudioRenderer
import androidx.media3.exoplayer.mediacodec.DefaultMediaCodecAdapterFactory
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.LoadEventInfo
import androidx.media3.exoplayer.source.MediaLoadData
import androidx.media3.exoplayer.source.MediaSource
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import xyz.luan.audioplayers.player.EqualizerVolume
import xyz.luan.audioplayers.player.MusicOutputRoute
import xyz.luan.audioplayers.player.PlaybackEqualizer

/**
 * Audio-only renderers for the media3 engine.
 *
 * High resolution: float output is on, and speed goes through the platform
 * `AudioTrack.setPlaybackParams` (audio output playback parameters). In
 * media3 1.11.1 `DefaultAudioSink` sends 24/32-bit PCM to a float
 * `AudioTrack` only with float output enabled; otherwise the decoder is asked
 * for 16-bit PCM and the low bits are lost. With float output its audio
 * processor chain (Sonic) is skipped for that PCM, so Sonic speed changes
 * would silently not apply; the platform playback parameters change speed
 * and pitch for every format instead, the same time-stretch MediaPlayer
 * uses for `setPlaybackParams`. The `DynamicsProcessing` equalizer is an
 * effect on the session in the platform mixer and works with either PCM
 * format, since offload stays disabled. Only songs that can hold more than
 * 16 bits are decoded as float, and none while skip silence is on (see
 * [Media3AudioRenderer]).
 *
 * Buffer size: see [MAX_BUFFERED_SPEED].
 */
internal fun media3AudioRenderers(
    context: Context,
    parametric: ParametricEqualizerDsp,
    clock: Media3PositionClock,
    tuning: Media3Tuning = Media3Tuning(),
    mixers: SongMixers = SongMixers(),
    skipSilence: () -> Boolean,
) = RenderersFactory { handler, _, audioListener, _, _ ->
    fun sink() = SongMixerSink(
        ParametricEqualizerSink(
            DefaultAudioSink.Builder(context)
                .setAudioProcessors(arrayOf(MixerRateProcessor(tuning)))
                .setEnableFloatOutput(true)
                .setEnableAudioOutputPlaybackParameters(true)
                .setAudioTrackBufferSizeProvider(cappedSpeedBufferSize(tuning, mixers))
                .build(),
            parametric,
        ),
        mixers,
    )
    val softwareSink = object : ForwardingAudioSink(sink()) {
        override fun getFormatSupport(format: Format): Int {
            if ((skipSilence() || tuning.bits == 16) && format.pcmEncoding == C.ENCODING_PCM_FLOAT) {
                return AudioSink.SINK_FORMAT_UNSUPPORTED
            }
            return super.getFormatSupport(format)
        }

        override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
            val position = super.getCurrentPositionUs(sourceEnded)
            if (position != AudioSink.CURRENT_POSITION_NOT_SET) clock.readAtMs = SystemClock.elapsedRealtime()
            return position
        }
    }
    arrayOf<Renderer>(
        Media3AudioRenderer(context, handler, audioListener, sink(), clock, tuning, skipSilence),
        // Give the device decoder and encoded passthrough first choice. The
        // software renderer decodes directly from the extractor's packets.
        FfmpegAudioRenderer(handler, audioListener, softwareSink),
    )
}

/** A sink with no use for the first frames of a song: they need no decoding. */
internal interface Media3SkippingSink {
    fun skips(timeUs: Long, streamOffsetUs: Long): Boolean
}

/** The same decoders without an output, see [Media3SongReader]. */
internal fun media3SilentRenderers(context: Context, tuning: Media3Tuning, sink: () -> AudioSink) =
    RenderersFactory { handler, _, audioListener, _, _ ->
        arrayOf<Renderer>(
            Media3AudioRenderer(context, handler, audioListener, sink(), Media3PositionClock(), tuning) {
                false
            },
            FfmpegAudioRenderer(handler, audioListener, sink()),
        )
    }

/**
 * What the user set by hand for the `AudioTrack`, read on media3's playback
 * thread as a decoder starts and as a track opens: from the next song on.
 */
internal class Media3Tuning(
    val synchronousCodec: Boolean = Media3Decoding.requiresSynchronousCodec(
        Build.VERSION.SDK_INT, Build.MANUFACTURER, Build.MODEL, Process.is64Bit(),
    ),
) {
    /** A single local file that already failed on the platform player. */
    @Volatile var compatibility = false

    /** 16 for 16-bit PCM, 32 for float, 0 for what the song holds. */
    @Volatile var bits = 0
        get() = if (compatibility) 16 else field

    /** The buffer at normal speed, 0 for media3's own size. */
    @Volatile var bufferMs = 0
        get() = if (compatibility) 0 else field

    // Keep the device decoder first unless it has already failed this
    // song and the bundled renderer can decode the actual stream.
    val selector = MediaCodecSelector { mime, secure, tunneling ->
        if (compatibility && !secure && !tunneling && FfmpegLibrary.supportsFormat(mime)) {
            emptyList()
        } else {
            MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling)
        }
    }
}

/**
 * When media3 last refreshed the position the app reads (see
 * [Media3Position]). It refreshes that value by reading the audio
 * renderer's clock, which is where [readAtMs] is set.
 */
internal class Media3PositionClock {
    @Volatile var readAtMs = 0L
}

/**
 * media3 asks every decoder for float PCM once the sink takes float, the
 * phone vendor's MP3 and AAC decoders included. This renderer asks for
 * 16-bit PCM instead wherever float holds nothing more (see
 * [Media3Decoding]): lossy songs and files of 16 bits or fewer.
 *
 * Skip silence: `DefaultAudioSink` skips silence in its audio processor
 * chain, which it bypasses for float PCM (see [media3AudioRenderers]). So
 * while [skipSilence] holds, every decoder is asked for 16-bit PCM, which
 * the chain and its silence detection process.
 *
 * A decoder already running keeps its encoding; the mode applies from the
 * next decoder start (the next source, or a queued item whose decoder cannot
 * be reused, as when a 24-bit song follows a 16-bit one).
 */
private class Media3AudioRenderer(
    context: Context,
    handler: Handler?,
    listener: AudioRendererEventListener?,
    sink: AudioSink,
    private val clock: Media3PositionClock,
    private val tuning: Media3Tuning,
    private val skipSilence: () -> Boolean,
) : MediaCodecAudioRenderer(
    context,
    DefaultMediaCodecAdapterFactory(context).apply {
        if (tuning.synchronousCodec) forceDisableAsynchronous()
    },
    tuning.selector,
    false, // Keep the default decoder fallback policy.
    handler,
    listener,
    sink,
) {
    /** The mode the running decoder was configured with; playback thread only. */
    private var decoding16Bit: Boolean? = null

    private val skipping = sink as? Media3SkippingSink

    override fun shouldSkipDecoderInputBuffer(buffer: DecoderInputBuffer): Boolean =
        skipping?.skips(buffer.timeUs, streamOffsetUs) == true || super.shouldSkipDecoderInputBuffer(buffer)

    override fun getPositionUs(): Long {
        clock.readAtMs = SystemClock.elapsedRealtime()
        return super.getPositionUs()
    }

    override fun getMediaFormat(
        format: Format,
        codecMimeType: String,
        codecMaxInputSize: Int,
        codecOperatingRate: Float,
    ): MediaFormat {
        val mediaFormat = super.getMediaFormat(format, codecMimeType, codecMaxInputSize, codecOperatingRate)
        val sixteen = decodes16Bit(format)
        if (sixteen && Build.VERSION.SDK_INT >= 24) {
            mediaFormat.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
        }
        decoding16Bit = sixteen
        return mediaFormat
    }

    override fun canReuseCodec(
        codecInfo: MediaCodecInfo,
        oldFormat: Format,
        newFormat: Format,
        isInitialization: Boolean,
    ): DecoderReuseEvaluation {
        val running = decoding16Bit
        if (running != null && running != decodes16Bit(newFormat)) {
            return DecoderReuseEvaluation(
                codecInfo.name,
                oldFormat,
                newFormat,
                DecoderReuseEvaluation.REUSE_RESULT_NO,
                DecoderReuseEvaluation.DISCARD_REASON_APP_OVERRIDE,
            )
        }
        return super.canReuseCodec(codecInfo, oldFormat, newFormat, isInitialization)
    }

    private fun decodes16Bit(format: Format): Boolean =
        Media3Decoding.sixteenBit(format.sampleMimeType, pcmBits(format.pcmEncoding), skipSilence(), tuning.bits)
}

/** The bit depth of a media3 PCM encoding, null when it names none. */
private fun pcmBits(encoding: Int): Int? = when (encoding) {
    C.ENCODING_PCM_8BIT -> 8
    C.ENCODING_PCM_16BIT, C.ENCODING_PCM_16BIT_BIG_ENDIAN -> 16
    C.ENCODING_PCM_24BIT, C.ENCODING_PCM_24BIT_BIG_ENDIAN -> 24
    C.ENCODING_PCM_32BIT, C.ENCODING_PCM_32BIT_BIG_ENDIAN, C.ENCODING_PCM_FLOAT -> 32
    else -> null
}

/**
 * The fastest speed the `AudioTrack` buffer is sized for. With platform
 * playback parameters media3 1.11.1 multiplies its PCM buffer (a fixed
 * 500 ms) by 8, the fastest `AudioTrack` speed, so it still holds that much
 * time at 8x. That makes 4 s at 1x. Once a song's end is in the buffer the
 * track is told to play out, so a song queued later than that opens a new
 * track at the handoff, and a short song before a queued one waits on the
 * buffer. The app plays at most 2x (the speed setting) times 1.2 (AutoMix),
 * so sizing for 2.5x keeps at least the 1x buffer's time up to 2.5x at
 * under a third of the size: 1.25 s at 1x. Volume
 * (`AudioTrack.setVolume`), speed, pitch and the session equalizer act after
 * this buffer, so its size does not delay them.
 */
private const val MAX_BUFFERED_SPEED = 2.5

/** `AudioTrack` playback parameter limits for speed and pitch. */
private const val MIN_PLAYBACK_SPEED = 0.125f
private const val MAX_PLAYBACK_SPEED = 8f
private const val MIN_PLAYBACK_PITCH = 0.25f
private const val MAX_PLAYBACK_PITCH = 4f

/**
 * The buffer while the parts of a song have sliders, which act before it: a
 * short one lets them be heard soon.
 */
private const val MIXER_BUFFER_MS = 400

private fun cappedSpeedBufferSize(tuning: Media3Tuning, mixers: SongMixers) =
    DefaultAudioSink.AudioTrackBufferSizeProvider { minBuffer, encoding, outputMode, frameSize, rate, bitrate, speed ->
        if (tuning.bufferMs > 0) {
            Media3Decoding.bufferBytes(tuning.bufferMs, rate, frameSize, minBuffer)
        } else if (mixers.wanted && outputMode == DefaultAudioSink.OUTPUT_MODE_PCM) {
            // `speed` is the highest one, not the one set.
            Media3Decoding.bufferBytes(MIXER_BUFFER_MS, rate, frameSize, minBuffer)
        } else {
            DefaultAudioSink.AudioTrackBufferSizeProvider.DEFAULT.getBufferSizeInBytes(
                minBuffer, encoding, outputMode, frameSize, rate, bitrate, speed.coerceAtMost(MAX_BUFFERED_SPEED),
            )
        }
    }

/**
 * Music attributes for the player. [spatialAudio] maps to the platform's
 * spatialization behavior on Android 12L and later: auto lets the system
 * spatialize what its spatializer supports, never keeps every song out of
 * it. Earlier releases ignore it.
 */
internal fun media3AudioAttributes(spatialAudio: Boolean): AudioAttributes =
    AudioAttributes.Builder()
        .setUsage(C.USAGE_MEDIA)
        .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
        .setSpatializationBehavior(
            if (spatialAudio) C.SPATIALIZATION_BEHAVIOR_AUTO else C.SPATIALIZATION_BEHAVIOR_NEVER,
        )
        .build()

/**
 * One media3 player of the `com.zarz.mornye/media3_player` channel. Every
 * method runs on the plugin's playback looper, which also owns the player.
 * [emit] delivers events to Dart; [MethodChannel.Result] calls are expected
 * to reach the main thread on their own.
 */
internal class Media3Player(
    context: Context,
    looper: Looper,
    private val emit: (Map<String, Any?>) -> Unit,
) : Player.Listener {
    private class Item(
        val id: String,
        val kind: Media3SourceKind,
        val descriptor: DescriptorSource?,
        val volume: Double?,
    ) {
        var prepared = false

        /** Where the player began to read it last, see [SongMixer.readFrom]. */
        var readFromMs = 0L

        /** The queued item's load failed for good: a [PlaybackException] code. */
        var failedCode: Int? = null
    }

    private val appContext = context.applicationContext
    private val handler = Handler(looper)
    private val sources = Media3SourceFactory(appContext)
    private val queue = Media3Queue<Item> { it.id }
    private val exo: ExoPlayer
    private val outputVolume: EqualizerVolume
    val sessionId: Int
    private var pending: MethodChannel.Result? = null
    private var stopped = false
    private var lastState: String? = null
    private var lastDurationMs: Long? = null
    private var nextItem = 0L
    private val equalizer = OutputEqualizer { session ->
        if (Build.VERSION.SDK_INT >= 28) PlaybackEqualizer(session)
        else error("Equalizer requires Android 9 or later")
    }
    private var equalizerRevision: Int? = null

    /** The parametric filters, which the platform equalizer cannot hold. */
    private val parametric = ParametricEqualizerDsp()
    private var released = false

    /** Read by the renderer on media3's playback thread. */
    @Volatile private var skipSilence = false

    /** Auto until Dart sends `setSpatialAudio`. */
    private var spatialAudio = true
    private val appliedSpatial = Media3SpatialAudio()
    private val manager = appContext.getSystemService(AudioManager::class.java)
    private val watchingRoute: Boolean
    private val checkRoute = Runnable {
        if (!released && queue.current != null) applySpatialAudio()
    }
    private val routes = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = changed()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = changed()

        private fun changed() {
            if (released || queue.current == null) return
            handler.removeCallbacks(checkRoute)
            handler.postDelayed(checkRoute, 750L)
        }
    }

    private val positionClock = Media3PositionClock()
    private val tuning = Media3Tuning()

    /** What the mixer of drums, bass and vocals asks for, and its work per song. */
    private var parts = PartsOrder()
    private val mixers = SongMixers()

    /** How much sound the open output holds, 0 without one. */
    private var outputBufferMs = 0L

    /** When a seek or a song change last set the position outright. */
    private var positionSetAtMs = 0L

    init {
        exo = ExoPlayer.Builder(
            appContext,
            media3AudioRenderers(appContext, parametric, positionClock, tuning, mixers) { skipSilence },
        )
            .setLooper(looper)
            // The app owns focus (audio_session) and becoming-noisy handling.
            .setAudioAttributes(media3AudioAttributes(appliedSpatial.enabled), false)
            .setHandleAudioBecomingNoisy(false)
            // Off until Dart sends `setSkipSilence`.
            .setSkipSilenceEnabled(false)
            .setWakeMode(C.WAKE_MODE_NONE)
            .build()
        outputVolume = EqualizerVolume { volume, _ -> exo.volume = volume }
        exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
            .setAudioOffloadPreferences(
                AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED)
                    .build(),
            )
            .build()
        exo.repeatMode = Player.REPEAT_MODE_OFF
        exo.shuffleModeEnabled = false
        // Reserve a stable session. Its mixer layout is known only once the
        // AudioTrack opens, even if an equalizer preset is already saved.
        val generated = manager?.generateAudioSessionId() ?: AudioManager.ERROR
        if (generated != AudioManager.ERROR) exo.audioSessionId = generated
        sessionId = exo.audioSessionId
        exo.addListener(this)
        exo.addAnalyticsListener(OutputTrace())
        exo.addAnalyticsListener(ReadingPlace())
        // A failed listener still leaves the source and resume checks in place.
        watchingRoute = Build.VERSION.SDK_INT >= 32 && manager != null &&
            runCatching { manager.registerAudioDeviceCallback(routes, handler) }.isSuccess
    }

    /**
     * What the phone's decoder and audio output did with a song, for the
     * app's log: the decoder that ran, the output opened for it, and the
     * first times that output ran dry. Noise or stutter that only one brand
     * of phone has shows here. Never a path or a title.
     */
    private inner class OutputTrace : AnalyticsListener {
        private var underruns = 0

        override fun onAudioInputFormatChanged(
            eventTime: AnalyticsListener.EventTime,
            format: Format,
            decoderReuseEvaluation: DecoderReuseEvaluation?,
        ) {
            val encoding = format.pcmEncoding
            trace(
                "source ${format.sampleMimeType} " +
                    "${Media3Decoding.encodingName(pcmBits(encoding), encoding == C.ENCODING_PCM_FLOAT)} " +
                    "${format.sampleRate} Hz ${format.channelCount} ch",
            )
        }

        override fun onAudioDecoderInitialized(
            eventTime: AnalyticsListener.EventTime,
            decoderName: String,
            initializedTimestampMs: Long,
            initializationDurationMs: Long,
        ) = trace("decoder $decoderName")

        override fun onAudioTrackInitialized(
            eventTime: AnalyticsListener.EventTime,
            audioTrackConfig: AudioSink.AudioTrackConfig,
        ) {
            updateEqualizerOutput { equalizer.opened(exo.audioSessionId) }
            underruns = 0
            val encoding = audioTrackConfig.encoding
            val frameBytes = Integer.bitCount(audioTrackConfig.channelConfig) * (pcmBits(encoding) ?: 0) / 8
            outputBufferMs = if (frameBytes == 0) 0L
            else audioTrackConfig.bufferSize * 1000L / frameBytes / audioTrackConfig.sampleRate
            trace(
                "output ${Media3Decoding.encodingName(pcmBits(encoding), encoding == C.ENCODING_PCM_FLOAT)} " +
                    "${audioTrackConfig.sampleRate} Hz, ${Integer.bitCount(audioTrackConfig.channelConfig)} ch, " +
                    "buffer ${audioTrackConfig.bufferSize} bytes",
            )
        }

        override fun onAudioTrackReleased(
            eventTime: AnalyticsListener.EventTime,
            audioTrackConfig: AudioSink.AudioTrackConfig,
        ) {
            outputBufferMs = 0
            updateEqualizerOutput { equalizer.closed() }
        }

        override fun onAudioUnderrun(
            eventTime: AnalyticsListener.EventTime,
            bufferSize: Int,
            bufferSizeMs: Long,
            elapsedSinceLastFeedMs: Long,
        ) {
            if (++underruns > UNDERRUNS_TRACED) return
            trace("output ran dry: buffer $bufferSizeMs ms, $elapsedSinceLastFeedMs ms since the last write")
        }

        override fun onAudioSinkError(eventTime: AnalyticsListener.EventTime, audioSinkError: Exception) =
            trace("output error ${audioSinkError.javaClass.simpleName}")

        override fun onAudioCodecError(eventTime: AnalyticsListener.EventTime, audioCodecError: Exception) =
            trace("decoder error ${audioCodecError.javaClass.simpleName}")

        private fun trace(message: String) {
            Log.i(TAG, message)
            if (!released) emit(mapOf("event" to "trace", "message" to message))
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setSource" -> setSource(
                call.argument<String>("uri") ?: return invalid(result, "uri is required"),
                call.argument<Boolean>("isLocal") ?: false,
                call.argument<Boolean>("compatibility") == true,
                result,
            )
            "play" -> { play(); result.success(null) }
            "pause" -> { exo.pause(); refreshState(); result.success(null) }
            "stop" -> { stop(); result.success(null) }
            "clearSource" -> { clearSource(); result.success(null) }
            "seek" -> {
                val position = call.argument<Number>("positionMs")?.toLong()
                    ?: return invalid(result, "positionMs is required")
                seekTo(position.coerceAtLeast(0))
                result.success(null)
            }
            "setVolume" -> {
                val volume = call.argument<Number>("volume")?.toDouble()
                    ?: return invalid(result, "volume is required")
                applyVolume(volume)
                result.success(null)
            }
            "setPlaybackParameters" -> {
                val speed = call.argument<Number>("speed")?.toFloat()
                if (speed == null || !speed.isFinite() || speed <= 0f) return invalid(result, "speed must be above 0")
                val pitch = call.argument<Number>("pitch")?.toFloat() ?: 1f
                if (!pitch.isFinite() || pitch <= 0f) return invalid(result, "pitch must be above 0")
                // Applied through AudioTrack.setPlaybackParams, which takes
                // a pitch from 0.25 to 4 (see media3AudioRenderers).
                exo.playbackParameters = PlaybackParameters(
                    speed.coerceIn(MIN_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED),
                    pitch.coerceIn(MIN_PLAYBACK_PITCH, MAX_PLAYBACK_PITCH),
                )
                result.success(null)
            }
            "isPlaying" -> result.success(exo.isPlaying)
            "getPosition" -> result.success(if (queue.current == null) 0L else positionMs())
            "getDuration" -> result.success(if (queue.current == null) null else knownDuration())
            "queueNext" -> result.success(queueNext(
                call.argument<String>("uri") ?: return invalid(result, "uri is required"),
                call.argument<Boolean>("isLocal") ?: false,
                call.argument<Number>("volume")?.toDouble(),
            ))
            "clearNext" -> { clearNext(); result.success(null) }
            "setSkipSilence" -> {
                val enabled = call.argument<Boolean>("enabled")
                    ?: return invalid(result, "enabled is required")
                // Live where the running decoder already gives 16-bit PCM;
                // otherwise from its next start (see Media3AudioRenderer).
                skipSilence = enabled
                exo.skipSilenceEnabled = enabled
                result.success(null)
            }
            "setOutput" -> {
                tuning.bits = call.argument<Int>("bits") ?: 0
                tuning.bufferMs = call.argument<Int>("bufferMs") ?: 0
                result.success(null)
            }
            "setSpatialAudio" -> {
                val enabled = call.argument<Boolean>("enabled")
                    ?: return invalid(result, "enabled is required")
                setSpatialAudio(enabled)
                result.success(null)
            }
            "setSongParts" -> {
                setSongParts(PartsOrder.parse { call.argument<Any>(it) })
                result.success(null)
            }
            "getSongParts" -> result.success(songParts())
            "setEqualizer" -> {
                val configuration = call.argument<Map<String, Any?>>("configuration")
                    ?: return invalid(result, "configuration is required")
                try {
                    equalizerRevision = call.argument<Int>("revision")
                    setEqualizer(configuration)
                    result.success(null)
                } catch (error: Exception) {
                    result.error(Media3Errors.EQUALIZER, error.message ?: "Equalizer failed", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        if (released) return
        released = true
        if (watchingRoute) {
            try {
                manager?.unregisterAudioDeviceCallback(routes)
            } catch (_: RuntimeException) {
                // A retired audio service must not prevent the player from releasing.
            }
        }
        handler.removeCallbacks(checkRoute)
        supersede()
        equalizer.configure(null)
        exo.removeListener(this)
        exo.release()
        retire(queue.clear())
        syncMixers()
        SongPartsModel.release(this)
    }

    private fun invalid(result: MethodChannel.Result, message: String) =
        result.error(Media3Errors.INVALID_ARGUMENT, message, null)

    private fun setSource(uri: String, isLocal: Boolean, compatibility: Boolean, result: MethodChannel.Result) {
        supersede()
        stopped = false
        lastDurationMs = null
        val kind = Media3SourceKind.classify(uri, isLocal)
        val built = kind?.let { build(it) }
        if (built == null) {
            exo.stop()
            exo.clearMediaItems()
            retire(queue.clear())
            syncMixers()
            refreshState()
            result.error(
                Media3Errors.SOURCE_ERROR,
                Media3Errors.SOURCE_MESSAGE,
                Media3Errors.sourceDetails(PlaybackException.getErrorCodeName(
                    if (kind == null) PlaybackException.ERROR_CODE_IO_UNSPECIFIED
                    else PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND,
                )),
            )
            return
        }
        val (item, source) = built
        tuning.compatibility = compatibility && isLocal && kind !is Media3SourceKind.Network
        exo.setWakeMode(if (kind is Media3SourceKind.Network) C.WAKE_MODE_NETWORK else C.WAKE_MODE_LOCAL)
        exo.playWhenReady = false
        applySpatialAudio(reopen = false)
        exo.setMediaSource(source, true)
        retire(queue.replace(item))
        syncMixers()
        pending = result
        exo.prepare()
    }

    /**
     * Applies live. New attributes make the sink reopen its `AudioTrack`,
     * which the platform attaches to the spatializer or not as it opens, and
     * drop the audio it had buffered (up to 1.25 s, see [MAX_BUFFERED_SPEED]).
     * Seeking to the current position decodes that audio again instead of
     * skipping it, for a short pause rather than a jump.
     */
    private fun setSpatialAudio(enabled: Boolean) {
        spatialAudio = enabled
        applySpatialAudio()
    }

    private fun applySpatialAudio(reopen: Boolean = true) {
        val stereo = if (spatialAudio) manager?.let { MusicOutputRoute.keepStereo(it) } else null
        if (!appliedSpatial.update(spatialAudio, stereo)) return
        exo.setAudioAttributes(media3AudioAttributes(appliedSpatial.enabled), false)
        if (reopen) reopenOutput()
    }

    /** Decodes from the position heard again, into a new output. */
    private fun reopenOutput() {
        val state = exo.playbackState
        if (queue.current != null && pending == null && state != Player.STATE_IDLE && state != Player.STATE_ENDED) {
            seekTo(positionMs())
        }
    }

    private fun seekTo(positionMs: Long) {
        exo.seekTo(positionMs)
        positionSetAtMs = SystemClock.elapsedRealtime()
        currentMixer?.sought(positionMs)
    }

    private val currentMixer: SongMixer? get() = queue.current?.let { mixers.byItem[it.id] }

    /** Notes where the player reads its songs from: estimated times depend on it. */
    private inner class ReadingPlace : AnalyticsListener {
        override fun onLoadStarted(
            eventTime: AnalyticsListener.EventTime,
            loadEventInfo: LoadEventInfo,
            mediaLoadData: MediaLoadData,
            retryCount: Int,
        ) {
            if (mediaLoadData.dataType != C.DATA_TYPE_MEDIA || eventTime.timeline.isEmpty) return
            val window = eventTime.timeline.getWindow(eventTime.windowIndex, Timeline.Window())
            val item = listOfNotNull(queue.current, queue.next).find { it.id == window.mediaItem.mediaId } ?: return
            item.readFromMs = maxOf(0, mediaLoadData.mediaStartTimeMs)
            mixers.byItem[item.id]?.readFrom(item.readFromMs)
        }
    }

    /**
     * The levels apply at once. Asking for the parts of the song playing
     * also swaps a long output buffer, after a short pause, for one through
     * which the sliders are heard soon.
     */
    private fun setSongParts(order: PartsOrder) {
        val starts = order.wanted && !parts.wanted
        parts = order
        mixers.wanted = order.wanted
        if (order.wanted) SongPartsModel.hold(this) else SongPartsModel.release(this)
        val reopens = starts && tuning.bufferMs == 0 && outputBufferMs > 2 * MIXER_BUFFER_MS
        if (reopens) reopenOutput()
        syncMixers(reopens)
    }

    /** Gives the songs of the playlist their mixers, and ends those of songs that left. */
    private fun syncMixers(jumped: Boolean = false) {
        val current = queue.current
        mixers.playing = current?.id?.takeIf { exo.playWhenReady }
        val next = queue.next
        if (parts.wanted) {
            if (current != null) {
                val created = mixerFor(current, if (current.prepared) positionMs() else 0)
                if (jumped) created?.sought(positionMs())
            }
            // The next song begins once this one needs nothing more.
            if (next != null && next.failedCode == null && currentMixer?.idle == true) mixerFor(next, 0)
        }
        for ((id, mixer) in mixers.byItem) {
            if (id == current?.id || id == next?.id) {
                mixer.set(parts)
            } else {
                mixers.byItem.remove(id)
                mixer.close()
            }
        }
    }

    /** The new mixer of [item], null when it has one. */
    private fun mixerFor(item: Item, positionMs: Long): SongMixer? {
        if (mixers.byItem.containsKey(item.id)) return null
        val source = Media3MixerSource(appContext, handler, tuning.compatibility) {
            sources.buildBeside(item.kind, item.descriptor)
        }
        val mixer = SongMixer(source, positionMs, playing = { mixers.playing == item.id }) {
            handler.post { if (!released) syncMixers() }
        }
        mixer.readFrom(item.readFromMs)
        mixers.byItem[item.id] = mixer
        return mixer
    }

    private fun songParts(): Map<String, Any?> {
        val mixer = currentMixer
        val state = when {
            !parts.wanted -> SongMixer.State.OFF
            else -> mixer?.state ?: SongMixer.State.PREPARING
        }
        val reply = mutableMapOf<String, Any?>("state" to state.label)
        mixer?.loudness(positionMs())?.let { (drums, bass, vocals, other) ->
            reply += mapOf("drums" to drums, "bass" to bass, "vocals" to vocals, "other" to other)
                .mapValues { it.value.toDouble() }
        }
        return reply
    }

    /** media3's last refreshed position plus the time played since, see [Media3Position]. */
    private fun positionMs(): Long = Media3Position.heard(
        refreshedMs = exo.currentPosition,
        playing = exo.isPlaying,
        ageMs = SystemClock.elapsedRealtime() - maxOf(positionClock.readAtMs, positionSetAtMs),
        speed = exo.playbackParameters.speed,
        durationMs = exo.duration,
    )

    private fun play() {
        stopped = false
        applySpatialAudio()
        if (exo.playbackState == Player.STATE_ENDED) {
            exo.seekToDefaultPosition()
            currentMixer?.sought(0)
        }
        exo.play()
        refreshState()
    }

    private fun stop() {
        supersede()
        exo.pause()
        exo.seekTo(0)
        currentMixer?.sought(0)
        stopped = true
        refreshState()
    }

    private fun clearSource() {
        supersede()
        exo.stop()
        exo.clearMediaItems()
        retire(queue.clear())
        syncMixers()
        stopped = true
        lastDurationMs = null
        refreshState()
    }

    private fun queueNext(uri: String, isLocal: Boolean, volume: Double?): Boolean {
        if (queue.current == null) return false
        val kind = Media3SourceKind.classify(uri, isLocal) ?: return false
        val (item, source) = build(kind, volume) ?: return false
        removeAfterCurrent()
        retire(requireNotNull(queue.queueNext(item)))
        exo.addMediaSource(source)
        syncMixers()
        return true
    }

    private fun clearNext() {
        removeAfterCurrent()
        retire(queue.clearNext())
        syncMixers()
    }

    private fun removeAfterCurrent() {
        if (exo.mediaItemCount > 1) exo.removeMediaItems(1, exo.mediaItemCount)
    }

    private fun build(kind: Media3SourceKind, volume: Double? = null): Pair<Item, MediaSource>? {
        val id = "media3-${++nextItem}"
        return try {
            val built = sources.build(kind, id) { error ->
                handler.post { onLoadFailed(id, error) }
            }
            Item(id, kind, built.descriptor, volume) to built.source
        } catch (error: Exception) {
            reportFailure("Could not open a ${kind.label} source", error)
            null
        }
    }

    private fun setEqualizer(configuration: Map<String, Any?>) {
        try {
            if (Build.VERSION.SDK_INT < 28) {
                check(configuration["enabled"] != true) { "Equalizer requires Android 9 or later" }
                parametric.disable()
                return
            }
            // The first decoded buffer already needs the PCM filters. Only
            // the session effect has to wait for the output to open.
            val remaining = parametric.configure(configuration)
            outputVolume.configure(remaining, pcmFiltered = parametric.active, updateEffect = equalizer::configure)
        } catch (error: Exception) {
            parametric.sessionFailed()
            equalizer.configure(null)
            throw error
        }
    }

    override fun onAudioSessionIdChanged(audioSessionId: Int) {
        updateEqualizerOutput { equalizer.sessionChanged(audioSessionId) }
    }

    /** A deferred effect failure must not interrupt playback or a newer preset. */
    private inline fun updateEqualizerOutput(update: () -> Unit) {
        if (released) return
        try {
            update()
        } catch (error: Exception) {
            parametric.sessionFailed()
            equalizer.configure(null)
            reportFailure("Equalizer unavailable on output", error)
            emit(mapOf("event" to "equalizerError", "revision" to equalizerRevision))
        }
    }

    private fun applyVolume(volume: Double) {
        outputVolume.set(volume.toFloat().coerceIn(0f, 1f))
    }

    private fun supersede() {
        val superseded = pending ?: return
        pending = null
        superseded.error(Media3Errors.SUPERSEDED, Media3Errors.SUPERSEDED_MESSAGE, null)
    }

    private fun retire(items: List<Item>) {
        items.forEach { it.descriptor?.retire() }
    }

    private fun knownDuration(): Long? = exo.duration.takeIf { it != C.TIME_UNSET && it >= 0 }

    private fun refreshState() {
        if (released) return
        val state = Media3Transport.state(
            hasItem = queue.current != null,
            idle = exo.playbackState == Player.STATE_IDLE,
            ended = exo.playbackState == Player.STATE_ENDED,
            playWhenReady = exo.playWhenReady,
            isPlaying = exo.isPlaying,
            stopped = stopped,
        ) ?: return
        if (state == lastState) return
        lastState = state
        emit(mapOf("event" to "state", "state" to state))
    }

    private fun refreshDuration() {
        if (pending != null || queue.current == null) return
        val duration = knownDuration() ?: return
        if (duration == lastDurationMs) return
        lastDurationMs = duration
        emit(mapOf("event" to "duration", "durationMs" to duration))
    }

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
        mixers.playing = queue.current?.id?.takeIf { playWhenReady }
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        when (playbackState) {
            Player.STATE_BUFFERING -> equalizer.beginBuffering()
            Player.STATE_READY -> {
                updateEqualizerOutput { equalizer.ready() }
                queue.current?.prepared = true
                val prepared = pending ?: return
                pending = null
                lastDurationMs = knownDuration()
                prepared.success(mapOf("durationMs" to lastDurationMs))
            }
            Player.STATE_ENDED -> {
                if (queue.current == null) return
                // Like MediaPlayer: a later seek must not restart playback.
                exo.playWhenReady = false
                val failed = queue.next?.takeIf { it.failedCode != null }
                if (failed != null) failQueued(failed) else emit(mapOf("event" to "completed"))
            }
        }
    }

    /**
     * The queued item's load failed for good while the current one played.
     * It leaves the media3 playlist at once, so the current item plays to
     * its end (and a short one starts at all); the end then reports it.
     */
    private fun onLoadFailed(id: String, error: IOException) {
        val next = queue.next ?: return
        if (released || next.id != id || next.failedCode != null) return
        val code = loadErrorCode(error)
        reportFailure("Queued source failed: ${PlaybackException.getErrorCodeName(code)}", error)
        next.failedCode = code
        removeAfterCurrent()
    }

    /** The current item ended before a failed queued one: report that one. */
    private fun failQueued(item: Item) {
        retire(requireNotNull(queue.advanceTo(item.id)))
        exo.stop()
        exo.clearMediaItems()
        item.volume?.let(::applyVolume)
        lastDurationMs = null
        syncMixers()
        emit(mapOf("event" to "transition"))
        emit(Media3Errors.errorEvent(PlaybackException.getErrorCodeName(requireNotNull(item.failedCode)), false))
    }

    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
        if (reason != Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) return
        advanceTo(mediaItem?.mediaId ?: return)
        applySpatialAudio()
    }

    /** The queued item became current; drop the finished one before it. */
    private fun advanceTo(id: String) {
        val removed = queue.advanceTo(id) ?: return
        if (removed.isNotEmpty()) exo.removeMediaItems(0, removed.size)
        retire(removed)
        val item = requireNotNull(queue.current)
        item.prepared = true
        item.volume?.let(::applyVolume)
        lastDurationMs = null
        syncMixers()
        emit(mapOf("event" to "transition"))
    }

    override fun onPlayerError(error: PlaybackException) {
        val code = error.errorCodeName
        reportFailure("Playback failed: $code", error)
        val waiting = pending
        if (waiting != null) {
            pending = null
            queue.current?.prepared = false
            exo.playWhenReady = false
            waiting.error(Media3Errors.SOURCE_ERROR, Media3Errors.SOURCE_MESSAGE, Media3Errors.sourceDetails(code))
            return
        }
        val current = queue.current
        emit(Media3Errors.errorEvent(code, current?.prepared == true))
        current?.prepared = false
        exo.playWhenReady = false
    }

    private fun reportFailure(context: String, error: Throwable) {
        val message = "$context (${Media3Errors.diagnostic(error)})"
        Log.w(TAG, message)
        if (!released) emit(mapOf("event" to "trace", "level" to "error", "message" to message))
    }

    override fun onEvents(player: Player, events: Player.Events) {
        if (events.containsAny(
                Player.EVENT_TIMELINE_CHANGED,
                Player.EVENT_MEDIA_ITEM_TRANSITION,
                Player.EVENT_PLAYBACK_STATE_CHANGED,
            )
        ) {
            refreshDuration()
        }
        refreshState()
    }

    private companion object {
        const val TAG = "Media3"

        /** Dry runs logged for one output; a broken one would flood the log. */
        const val UNDERRUNS_TRACED = 5
    }
}
