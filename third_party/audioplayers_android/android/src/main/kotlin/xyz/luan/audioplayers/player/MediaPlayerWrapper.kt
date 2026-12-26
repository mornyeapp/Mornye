package xyz.luan.audioplayers.player

import android.media.AudioRouting
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.annotation.RequiresApi
import xyz.luan.audioplayers.AudioContextAndroid
import xyz.luan.audioplayers.source.Source

class MediaPlayerWrapper(
    private val wrappedPlayer: WrappedPlayer,
    private val mediaPlayer: MediaPlayer = MediaPlayer(),
) : PlayerWrapper {
    private var released = false
    private var started = false
    private var equalizer: RoutedEqualizer? = null
    private var limitVolume = false
    private var left = 1f
    private var right = 1f
    private val mixedOutput = MixedOutput(wrappedPlayer, mediaPlayer.audioSessionId)
    private var playbackParamsApplied = false

    init {
        configureMediaPlayer()
    }

    fun setEqualizer(configuration: Map<String, Any?>) {
        if (Build.VERSION.SDK_INT < 28) {
            check(configuration["enabled"] != true) { "Equalizer requires Android 9 or later" }
            return
        }
        try {
            val settings = EqualizerSettings.parse(configuration)
            if (settings == null || settings.flat) {
                clearEffect()
                setVolumeLimit(settings?.limiter == true)
                return
            }
            setVolumeLimit(false)
            val routed = equalizer ?: RoutedEqualizer(mediaPlayer) { revision ->
                // A failed boost has its volume compensation removed in Dart.
                // Do not reapply it on resume without a fresh configuration.
                equalizer = null
                wrappedPlayer.handleLog("mornye.equalizerFailed:$revision")
            }.also { equalizer = it }
            routed.configure(settings, configuration["revision"] as? Int, started)
        } catch (error: Exception) {
            clearEffect()
            setVolumeLimit(false)
            throw error
        }
    }

    private fun clearEffect() {
        if (Build.VERSION.SDK_INT >= 28) equalizer?.suspendOutput()
        equalizer = null
    }

    private fun suspendOutput() {
        started = false
        if (Build.VERSION.SDK_INT >= 28) equalizer?.suspendOutput()
    }

    /** MediaPlayer starts [next] the moment this player completes; null unlinks. */
    fun setNext(next: MediaPlayerWrapper?) {
        mediaPlayer.setNextMediaPlayer(next?.mediaPlayer)
    }

    private fun configureMediaPlayer() {
        mediaPlayer.apply {
            setOnPreparedListener { if (!released) wrappedPlayer.onPrepared() }
            setOnCompletionListener {
                if (!released) {
                    suspendOutput()
                    wrappedPlayer.onCompletion()
                }
            }
            setOnSeekCompleteListener { if (!released) wrappedPlayer.onSeekComplete() }
            setOnErrorListener { _, what, extra ->
                if (released) true else {
                    suspendOutput()
                    wrappedPlayer.onError(what, extra)
                }
            }
            setOnBufferingUpdateListener { _, percent ->
                if (!released) wrappedPlayer.onBuffering(percent)
            }
        }
        wrappedPlayer.context.setAttributesOnPlayer(mediaPlayer, wrappedPlayer.spatialAudio)
        if (wrappedPlayer.context.stayAwake) {
            mediaPlayer.setWakeMode(wrappedPlayer.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
        }
    }

    override fun getDuration(): Int? {
        // media player returns -1 if the duration is unknown
        return mediaPlayer.duration.takeUnless { it == -1 }
    }

    override fun getCurrentPosition(): Int {
        return mediaPlayer.currentPosition
    }

    override fun setVolume(leftVolume: Float, rightVolume: Float) {
        left = leftVolume
        right = rightVolume
        val scale = if (limitVolume) EqualizerSettings.volumeScale(left, right) else 1f
        mediaPlayer.setVolume(left * scale, right * scale)
    }

    private fun setVolumeLimit(active: Boolean) {
        if (limitVolume == active) return
        limitVolume = active
        setVolume(left, right)
    }

    /** Applies [rate] with the player's pitch (see [WrappedPlayer.pitchAt]). */
    override fun setRate(rate: Float) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pitch = wrappedPlayer.pitchAt(rate)
            // Normal playback does not need the platform's time-stretch path.
            // Once changed, still apply 1.0 to restore the original speed.
            if (rate == 1.0f && pitch == 1.0f && !playbackParamsApplied) return
            mediaPlayer.playbackParams = mediaPlayer.playbackParams.setSpeed(rate).setPitch(pitch)
            playbackParamsApplied = true
        } else if (rate != 1.0f) {
            error("Changing the playback rate is only available for Android M/23+ or using LOW_LATENCY mode.")
        }
    }

    override fun setSource(source: Source) {
        reset()
        // Idle again, so the current spatialization choice applies to this source.
        wrappedPlayer.context.setAttributesOnPlayer(mediaPlayer, wrappedPlayer.spatialAudio)
        source.setForMediaPlayer(mediaPlayer)
    }

    override fun setLooping(looping: Boolean) {
        mediaPlayer.isLooping = looping
    }

    override fun start() {
        mixedOutput.hold(true)
        setRate(wrappedPlayer.rate)
        // Do not depend on setPlaybackParams implicitly starting the output.
        mediaPlayer.start()
        started = true
        if (Build.VERSION.SDK_INT >= 28) equalizer?.start()
    }

    override fun pause() {
        mediaPlayer.pause()
        suspendOutput()
        mixedOutput.hold(false)
    }

    override fun stop() {
        mediaPlayer.stop()
        suspendOutput()
        mixedOutput.hold(false)
    }

    override fun release() {
        // Retiring a preparing network source may still deliver queued callbacks.
        // They belong to this output, not the next one on the WrappedPlayer.
        released = true
        clearEffect()
        mixedOutput.close()
        mediaPlayer.reset()
        mediaPlayer.release()
    }

    override fun seekTo(position: Int) {
        mediaPlayer.seekTo(position)
    }

    override fun updateContext(context: AudioContextAndroid) {
        context.setAttributesOnPlayer(mediaPlayer, wrappedPlayer.spatialAudio)
        if (context.stayAwake) {
            mediaPlayer.setWakeMode(wrappedPlayer.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
        }
    }

    override fun prepare() {
        mediaPlayer.prepareAsync()
    }

    override fun reset() {
        started = false
        clearEffect()
        limitVolume = false
        mixedOutput.hold(false)
        mediaPlayer.reset()
    }

    override fun isLiveStream(): Boolean {
        val duration = getDuration()
        return duration == null || duration == 0
    }
}

/**
 * A prepared MediaPlayer already has a session ID, but its mixer might not
 * exist yet. Attaching then can leave a stereo effect on a spatialized output.
 * Keep this on the player's looper so stop/reset can retire pending work.
 */
@RequiresApi(28)
private class RoutedEqualizer(
    private val player: MediaPlayer,
    private val rejected: (Int?) -> Unit,
) {
    private val handler = Handler(Looper.myLooper() ?: Looper.getMainLooper())
    private val checkRoute = Runnable { attachWhenReady() }
    private val listener = AudioRouting.OnRoutingChangedListener { attachWhenReady() }
    private lateinit var settings: EqualizerSettings
    private var revision: Int? = null
    private var listening = false
    private var attempts = 0
    private var device = 0
    private var effect: PlaybackEqualizer? = null

    fun configure(next: EqualizerSettings, revision: Int?, started: Boolean) {
        settings = next
        this.revision = revision
        if (started) start()
    }

    fun start() {
        if (!listening) {
            try {
                player.addOnRoutingChangedListener(listener, handler)
            } catch (_: Exception) {
                rejected(revision)
                return
            }
            listening = true
            attempts = 0
        }
        attachWhenReady()
    }

    private fun attachWhenReady() {
        if (!listening) return
        handler.removeCallbacks(checkRoute)
        try {
            val route = if (player.isPlaying) player.routedDevice else null
            if (route == null) {
                // Some devices miss the first routing callback at start().
                // Bound the fallback checks and keep listening for a late route.
                if (attempts < 7) handler.postDelayed(checkRoute, 16L shl attempts++)
                return
            }
            attempts = 0
            if (device != route.id) {
                effect?.close()
                effect = null
                device = route.id
            }
            val current = effect ?: PlaybackEqualizer(player.audioSessionId).also { effect = it }
            current.configure(settings)
        } catch (_: Exception) {
            suspendOutput()
            rejected(revision)
        }
    }

    fun suspendOutput() {
        if (!listening) return
        listening = false
        handler.removeCallbacks(checkRoute)
        try {
            player.removeOnRoutingChangedListener(listener)
        } catch (_: IllegalStateException) {
            // The media service may already have retired a failed player.
        } finally {
            effect?.close()
            effect = null
        }
    }
}
