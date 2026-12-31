package xyz.luan.audioplayers.player

import android.media.AudioRouting
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import androidx.annotation.RequiresApi
import xyz.luan.audioplayers.AudioContextAndroid
import xyz.luan.audioplayers.source.Source
import java.io.File
import java.io.FileDescriptor

class MediaPlayerWrapper(
    private val wrappedPlayer: WrappedPlayer,
    private val mediaPlayer: MediaPlayer = MediaPlayer(),
) : PlayerWrapper, Handover.Side {
    private var released = false
    private var handover: Handover? = null
    private var equalizerConfiguration: Map<String, Any?>? = null
    private var started = false
    private var equalizer: RoutedEqualizer? = null
    private val volume = EqualizerVolume(mediaPlayer::setVolume)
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
        equalizerConfiguration = configuration
        try {
            volume.configure(EqualizerSettings.parse(configuration)) { settings ->
                if (settings == null) {
                    clearEffect()
                    return@configure
                }
                val routed = equalizer ?: RoutedEqualizer(mediaPlayer) { revision ->
                    // A failed boost has its volume compensation removed in Dart.
                    // Do not reapply it on resume without a fresh configuration.
                    equalizer = null
                    wrappedPlayer.handleLog("mornye.equalizerFailed:$revision")
                }.also { equalizer = it }
                routed.configure(settings, configuration["revision"] as? Int, started)
            }
        } catch (error: Exception) {
            clearEffect()
            throw error
        }
    }

    fun handEqualizerTo(following: MediaPlayerWrapper) {
        val configuration = equalizerConfiguration ?: return
        runCatching { following.setEqualizer(configuration) }
            .onFailure { wrappedPlayer.handleLog("Equalizer unavailable: ${it.message}") }
    }

    /** Prepares [copy] for [handover], which gets the callbacks until it has ended. */
    fun open(copy: FileDescriptor, handover: Handover) {
        this.handover = handover
        try {
            applyAttributes(wrappedPlayer.context)
            // Opened again: players that share a descriptor would also share its reading place.
            ParcelFileDescriptor.dup(copy).use { shared ->
                ParcelFileDescriptor.open(
                    File("/proc/self/fd/${shared.fd}"),
                    ParcelFileDescriptor.MODE_READ_ONLY,
                ).use { mediaPlayer.setDataSource(it.fileDescriptor) }
            }
            mediaPlayer.prepareAsync()
        } catch (error: Exception) {
            wrappedPlayer.handleLog("The copy of a song could not be opened: ${error.message}")
            handover.fail()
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
            setOnPreparedListener {
                if (!released && handover?.opened() != true) wrappedPlayer.onPrepared()
            }
            setOnCompletionListener {
                if (!released) {
                    suspendOutput()
                    wrappedPlayer.onCompletion()
                }
            }
            setOnSeekCompleteListener {
                if (!released && handover?.arrived() != true) wrappedPlayer.onSeekComplete()
            }
            setOnErrorListener { _, what, extra ->
                if (released || handover?.fail() == true) true else {
                    suspendOutput()
                    wrappedPlayer.onError(what, extra)
                }
            }
            setOnBufferingUpdateListener { _, percent ->
                if (!released) wrappedPlayer.onBuffering(percent)
            }
        }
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

    override fun isSounding(): Boolean = mediaPlayer.isPlaying

    override fun setVolume(leftVolume: Float, rightVolume: Float) {
        volume.set(leftVolume, rightVolume)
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
        applyAttributes(wrappedPlayer.context)
        source.setForMediaPlayer(mediaPlayer)
    }

    private fun applyAttributes(context: AudioContextAndroid) {
        val spatial = wrappedPlayer.spatialAudio && MusicOutputRoute.keepStereo(wrappedPlayer.audioManager) != true
        context.setAttributesOnPlayer(mediaPlayer, spatial)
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
        applyAttributes(context)
        if (context.stayAwake) {
            mediaPlayer.setWakeMode(wrappedPlayer.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
        }
    }

    override fun prepare() {
        mediaPlayer.prepareAsync()
    }

    override fun reset() {
        started = false
        handover = null
        equalizerConfiguration = null
        clearEffect()
        volume.reset()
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
