package com.zarz.mornye

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.media.AudioRouting
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import kotlin.math.round

/** Several slider positions can select the same absolute volume on a Bluetooth device. */
internal fun changedMusicStep(fraction: Double, current: Int, maximum: Int): Int? {
    if (!fraction.isFinite() || maximum <= 0) return null
    val step = round(fraction.coerceIn(0.0, 1.0) * maximum).toInt()
    return step.takeUnless { it == current }
}

/** Engine-owned (not Activity-owned), so playback survives backgrounding. */
class UsbBitPerfectPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private lateinit var route: MethodChannel
    private lateinit var spatialAudio: EventChannel
    private var spatialAudioEvents: SpatialAudioEvents? = null
    private lateinit var usbOutput: EventChannel
    private var usbOutputEvents: UsbOutputEvents? = null
    private var engine: UsbPcmPlayback? = null
    private var direct: UsbDirectPlayback? = null
    private var useDirect = false
    internal val hasDirectOutput: Boolean get() = useDirect && direct?.hasOpenOutput == true
    private var hiRes: HiResPlayback? = null
    private var useHiRes = false
    private lateinit var appContext: Context
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods = MethodChannel(binding.binaryMessenger, "com.zarz.mornye/usb_pcm")
        events = EventChannel(binding.binaryMessenger, "com.zarz.mornye/usb_pcm/events")
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
        appContext = binding.applicationContext
        route = MethodChannel(binding.binaryMessenger, "com.zarz.mornye/audio_route")
        route.setMethodCallHandler { call, result ->
            if (call.method == "setMusicVolume") {
                runCatching {
                    val manager = appContext.getSystemService(AudioManager::class.java)
                    val stream = AudioManager.STREAM_MUSIC
                    // Read the current route's real level on every write. The device
                    // or the volume keys may have changed it since the last drag.
                    val step = changedMusicStep(
                        requireNotNull(call.argument<Double>("fraction")),
                        manager.getStreamVolume(stream),
                        manager.getStreamMaxVolume(stream),
                    )
                    if (step != null) manager.setStreamVolume(stream, step, 0)
                }.onSuccess { result.success(null) }
                    .onFailure { result.error("music_volume", it.message, null) }
                return@setMethodCallHandler
            }
            val read: (Context, String?) -> Any? = when (call.method) {
                "read" -> AudioRouteInfo::read
                "channels" -> AudioRouteInfo::channels
                else -> return@setMethodCallHandler result.notImplemented()
            }
            val path = call.argument<String>("path")
            // Opening an extractor touches storage; keep it off the main thread.
            Thread {
                val info = runCatching { read(appContext, path) }
                main.post {
                    info.onSuccess(result::success)
                        .onFailure { result.error("audio_route", it.message, null) }
                }
            }.start()
        }
        spatialAudio = EventChannel(binding.binaryMessenger, "com.zarz.mornye/spatial_audio")
        spatialAudio.setStreamHandler(SpatialAudioEvents(appContext).also { spatialAudioEvents = it })
        usbOutput = EventChannel(binding.binaryMessenger, "com.zarz.mornye/usb_output")
        usbOutput.setStreamHandler(UsbOutputEvents(appContext).also { usbOutputEvents = it })
    }

    private fun directPlayback(): UsbDirectPlayback =
        direct ?: UsbDirectPlayback(appContext) { event ->
            main.post { sink?.success(event) }
        }.also { direct = it }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "volumeProfile" || call.method == "setSoftwareVolume") {
            // Settings can ask for access before opening any track. Do not
            // change which playback engine owns the transport commands.
            directPlayback().command(call) { value, error ->
                main.post {
                    if (error == null) result.success(value)
                    else result.error("usb_volume", error, null)
                }
            }
            return
        }
        if (call.method == "outputPresent") {
            // AAudio exclusive opens the phone's own output; an unreadable answer counts as present.
            val phoneOutput = call.argument<Boolean>("direct") != true && call.argument<Boolean>("dapExclusive") == true
            result.success(phoneOutput || runCatching { UsbOutputEvents.attached(appContext) != null }.getOrDefault(true))
            return
        }
        if (call.method == "callActive") {
            // Ringing, a phone call or a voice/video call in another app.
            val mode = appContext.getSystemService(AudioManager::class.java).mode
            result.success(
                mode == AudioManager.MODE_RINGTONE || mode == AudioManager.MODE_IN_CALL ||
                    mode == AudioManager.MODE_IN_COMMUNICATION || mode == AudioManager.MODE_CALL_SCREENING,
            )
            return
        }
        if (call.method == "endSession") {
            // Only Direct USB changes the DAC's own level.
            val playback = direct
            if (playback == null) result.success(null)
            else playback.command(call) { _, _ -> main.post { result.success(null) } }
            return
        }
        if (call.method == "prepare") {
            if (useHiRes) hiRes?.command(MethodCall("stop", null)) { _, _ -> }
            else if (useDirect) direct?.command(MethodCall("stop", null)) { _, _ -> }
            else if (Build.VERSION.SDK_INT >= 34) engine?.command(MethodCall("stop", null)) { _, _ -> }
            useDirect = call.argument<Boolean>("direct") == true
            useHiRes = !useDirect && call.argument<Boolean>("dapExclusive") == true
            if (useHiRes && hiRes == null) {
                hiRes = HiResPlayback(appContext) { event -> main.post { sink?.success(event) } }
            }
            if (useDirect) directPlayback()
            if (!useHiRes && !useDirect && Build.VERSION.SDK_INT >= 34 && engine == null) {
                engine = UsbPcmPlayback(appContext) { event -> main.post { sink?.success(event) } }
            }
        }
        if (useHiRes) {
            hiRes?.command(call) { value, error ->
                main.post {
                    if (error == null) result.success(value)
                    else result.error("aaudio_exclusive", error, value)
                }
            }
            return
        }
        if (useDirect) {
            direct?.command(call) { value, error ->
                main.post {
                    if (error == null) result.success(value)
                    else result.error("usb_direct", error, null)
                }
            }
            return
        }
        val playback = engine
        if (Build.VERSION.SDK_INT < 34 || playback == null) {
            result.success(if (call.method == "prepare") mapOf("reason" to "android_version") else null)
            return
        }
        playback.command(call) { value, error ->
            main.post {
                if (error == null) result.success(value)
                else result.error("usb_pcm", error, null)
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        route.setMethodCallHandler(null)
        spatialAudio.setStreamHandler(null)
        spatialAudioEvents?.onCancel(null)
        spatialAudioEvents = null
        usbOutput.setStreamHandler(null)
        usbOutputEvents?.onCancel(null)
        usbOutputEvents = null
        sink = null
        direct?.dispose()
        direct = null
        hiRes?.dispose()
        hiRes = null
        if (Build.VERSION.SDK_INT >= 34) engine?.dispose()
        engine = null
    }
}

@RequiresApi(34)
private class UsbPcmPlayback(context: Context, private val emit: (Map<String, Any>) -> Unit) {
    private val manager = context.getSystemService(AudioManager::class.java)
    private val thread = HandlerThread("Mornye-USB-PCM").apply { start() }
    private val worker = Handler(thread.looper)
    private val wakeLock = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Mornye:UsbPcm")
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    private var source: UsbPcmSource? = null
    private var track: AudioTrack? = null
    private var device: AudioDeviceInfo? = null
    private var mixer: AudioMixerAttributes? = null
    private var token = 0
    private var rate = 0
    private var channels = 0
    private var sourceBits = 0
    private var outputBits = 0
    private var durationUs = 0L
    private var positionBaseUs = 0L
    private var seekTargetUs = 0L
    private var needTimestamp = true
    private var framesWritten = 0L
    private var previousHead = 0L
    private var headWrap = 0L
    private var outputEnded = false
    private var playing = false
    private var invalidRoute = false
    private var nextRouteCheck = 0L
    private var pending: ByteBuffer? = null
    @Volatile private var revision = 0
    private val routing = AudioRouting.OnRoutingChangedListener {
        if (playing && track?.routedDevice?.id != device?.id) suspendRoute()
    }
    private val mixerListener = AudioManager.OnPreferredMixerAttributesChangedListener { attr, changedDevice, value ->
        if (attr.usage == AudioAttributes.USAGE_MEDIA && changedDevice.id == device?.id && value != mixer) {
            suspendRoute()
        }
    }

    init {
        manager.addOnPreferredMixerAttributesChangedListener({ runnable -> worker.post(runnable) }, mixerListener)
    }

    fun command(call: MethodCall, done: (Any?, String?) -> Unit) {
        val commandRevision = if (call.method == "prepare" || call.method == "stop") ++revision else revision
        worker.post {
            try {
                val value: Any? = when (call.method) {
                    "prepare" -> {
                        closeSource()
                        token = call.argument<Int>("token") ?: 0
                        try {
                            prepare(requireNotNull(call.argument<String>("path")), commandRevision,
                                OutputTuning(call.argument("tuning")))
                        } catch (error: Exception) {
                            val info = (error as? UsbDirectException)?.info ?: source?.info
                            closeSource()
                            val reason = (error as? Unavailable)?.reason ?: (error as? UsbDirectException)?.reason ?: "format"
                            val detail = listOfNotNull(info?.describe(), error.message ?: "USB preparation failed").joinToString(": ")
                            android.util.Log.i("UsbPcm", "Using normal output ($reason): $detail")
                            buildMap {
                                info?.let { putAll(it.toMap()) }
                                put("reason", reason)
                                put("detail", detail)
                                if (reason == UsbDirectFormats.DAC_FORMAT && sourceBits > 0) put("bitDepth", sourceBits)
                            }
                        }
                    }
                    "resume" -> { resume(); null }
                    "pause" -> { pause(); null }
                    "seek" -> { seek((call.argument<Number>("position")?.toLong() ?: 0) * 1000); null }
                    "stop" -> { closeSource(); null }
                    "position" -> positionUs() / 1000
                    "status" -> mapOf("token" to token, "reason" to when {
                        invalidRoute -> "route_changed"
                        track == null -> "idle"
                        playing -> "active"
                        else -> "ready"
                    })
                    else -> error("Unknown USB PCM command")
                }
                done(value, null)
            } catch (error: Exception) { done(null, error.message ?: "USB playback failed") }
        }
    }

    private class Unavailable(val reason: String) : Exception(reason)

    private fun prepare(path: String, expectedRevision: Int, tuning: OutputTuning): Map<String, Any> {
        val usb = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        } ?: throw Unavailable("no_usb")
        val supported = manager.getSupportedMixerAttributes(usb).filter {
            it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
        }
        // The phone's own choice for this DAC: no song or setting changes it.
        if (supported.isEmpty()) throw Unavailable("mixer_unavailable")
        // Stereo Dolby reaches the DAC as decoded PCM, past the system's
        // resampling. More channels are refused: they are for the spatializer.
        val pcm = UsbPcmSource(path, UsbDirectFormats.DOLBY_DECODE,
            android.os.SystemClock.elapsedRealtime() + 5000).also { source = it }
        rate = pcm.rate
        channels = pcm.channels
        sourceBits = pcm.bits
        durationUs = pcm.durationUs
        val mask = if (channels == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        val matching = supported.filter { it.format.sampleRate == rate && it.format.channelMask == mask }
        val depths = matching.map { bits(it.format.encoding) }
        // Android offers this DAC no bit-perfect mixer at the song's rate and depth.
        outputBits = (if (pcm.info.lossy) BitPerfectPcm.lossyOutputBits(sourceBits, depths, tuning.usbBits)
            else BitPerfectPcm.outputBits(sourceBits, depths, tuning.usbBits))
            ?: throw Unavailable(UsbDirectFormats.DAC_FORMAT)
        val selected = matching.first { bits(it.format.encoding) == outputBits }
        device = usb
        mixer = selected
        if (!manager.setPreferredMixerAttributes(attributes, usb, selected)) throw Unavailable("unsupported")
        val minimum = AudioTrack.getMinBufferSize(rate, mask, selected.format.encoding)
        if (minimum <= 0) throw Unavailable("format")
        val frameBytes = channels * (outputBits / 8)
        val buffer = if (tuning.usbBufferMs > 0) maxOf(minimum, (rate.toLong() * tuning.usbBufferMs / 1000).toInt() * frameBytes)
            else maxOf(minimum * 2, rate / 5 * frameBytes)
        val audio = AudioTrack.Builder().setAudioAttributes(attributes).setAudioFormat(selected.format)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(buffer)
            .build().also { track = it }
        if (audio.state != AudioTrack.STATE_INITIALIZED || !audio.setPreferredDevice(usb) ||
            audio.sampleRate != rate || audio.audioFormat != selected.format.encoding ||
            audio.channelCount != channels) throw Unavailable("format")
        audio.addOnRoutingChangedListener(routing, worker)
        // Never change STREAM_MUSIC volume: the DAC owns volume in this mode.
        audio.setVolume(1f)
        val deadline = android.os.SystemClock.elapsedRealtime() + 5000
        while (pending == null && !outputEnded) {
            if (revision != expectedRevision) throw Unavailable("cancelled")
            if (android.os.SystemClock.elapsedRealtime() > deadline) throw Unavailable(UsbDirectFormats.TIMEOUT)
            decode()
            if (pending == null) Thread.sleep(2)
        }
        return pcm.info.toMap() + mapOf("ready" to true, "device" to usb.productName.toString(),
            "sampleRate" to rate, "bitDepth" to outputBits, "duration" to durationUs / 1000)
    }

    private fun bits(encoding: Int): Int = when (encoding) {
        AudioFormat.ENCODING_PCM_16BIT -> 16
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> 24
        AudioFormat.ENCODING_PCM_32BIT -> 32
        else -> 0
    }

    private fun decode() {
        val pcm = source ?: return
        if (pending != null || outputEnded) return
        val buffer = pcm.read(outputBits)
        outputEnded = pcm.ended
        if (buffer != null && buffer.hasRemaining()) {
            if (needTimestamp) {
                positionBaseUs = pcm.bufferTimeUs
                needTimestamp = false
            }
            pending = buffer
        }
    }

    private fun verifiedRoute(): Boolean = track?.routedDevice?.id == device?.id &&
        device?.let { manager.getPreferredMixerAttributes(attributes, it) == mixer } == true

    private fun resume() {
        val audio = track ?: error("No USB source")
        check(!invalidRoute) { "USB route changed; reopen the track" }
        audio.play()
        // Do not write any samples until the route actually resolves to our DAC.
        if (!verifiedRoute()) {
            audio.pause()
            invalidRoute = true
            emit(mapOf("token" to token, "event" to "paused", "reason" to "route_changed"))
            error("USB route could not be verified")
        }
        playing = true
        if (!wakeLock.isHeld) wakeLock.acquire()
        emit(mapOf("token" to token, "event" to "active"))
        worker.removeCallbacks(pump)
        worker.post(pump)
    }

    private val pump = object : Runnable {
        override fun run() {
            if (!playing) return
            try {
                val now = android.os.SystemClock.elapsedRealtime()
                if (now >= nextRouteCheck) {
                    if (!verifiedRoute()) { suspendRoute(); return }
                    // The two listeners above report a change at once.
                    nextRouteCheck = now + 1000
                }
                // Bounded nonblocking writes keep transport commands responsive
                // even when a DAC stops consuming samples.
                for (attempt in 0 until 8) {
                    decode()
                    val buffer = pending ?: break
                    val written = requireNotNull(track).write(buffer, buffer.remaining(), AudioTrack.WRITE_NON_BLOCKING)
                    check(written >= 0) { "USB write failed: $written" }
                    framesWritten += written / (channels * (outputBits / 8))
                    if (buffer.hasRemaining()) break
                    pending = null
                }
                val playedFrames = headFrames()
                if (outputEnded && pending == null && playedFrames >= framesWritten) {
                    pause()
                    emit(mapOf("token" to token, "event" to "complete"))
                } else {
                    val bufferedMs = (framesWritten - playedFrames).coerceAtLeast(0L) * 1000L /
                        rate.toLong().coerceAtLeast(1L)
                    worker.postDelayed(
                        this,
                        if (!outputEnded && bufferedMs > 80L) (bufferedMs / 4L).coerceIn(15L, 40L) else 5L,
                    )
                }
            } catch (error: Exception) {
                android.util.Log.w("UsbPcm", "PCM playback stopped", error)
                suspendRoute()
            }
        }
    }

    private fun pause() {
        playing = false
        worker.removeCallbacks(pump)
        if (wakeLock.isHeld) wakeLock.release()
        runCatching {
            if (track?.playState == AudioTrack.PLAYSTATE_PLAYING) track?.pause()
        }
    }

    private fun suspendRoute() {
        pause()
        invalidRoute = true
        emit(mapOf("token" to token, "event" to "paused", "reason" to "route_changed"))
    }

    private fun headFrames(): Long {
        val head = (track?.playbackHeadPosition?.toLong() ?: 0) and 0xffffffffL
        if (head < previousHead) headWrap += 1L shl 32
        previousHead = head
        return headWrap + head
    }
    private fun positionUs(): Long = positionBaseUs + if (rate > 0) headFrames() * 1000000 / rate else 0

    private fun seek(positionUs: Long) {
        val wasPlaying = playing
        pause()
        track?.flush()
        seekTargetUs = if (durationUs > 0) positionUs.coerceIn(0, durationUs - 1)
            else positionUs.coerceAtLeast(0)
        source?.seek(seekTargetUs)
        positionBaseUs = seekTargetUs
        framesWritten = 0
        previousHead = 0
        headWrap = 0
        needTimestamp = true
        pending = null
        outputEnded = false
        if (wasPlaying) resume()
    }

    private fun closeSource() {
        pause()
        track?.let { audio ->
            runCatching { audio.removeOnRoutingChangedListener(routing) }
            runCatching { audio.release() }
        }
        track = null
        runCatching { source?.close() }
        source = null
        device?.let { runCatching { manager.clearPreferredMixerAttributes(attributes, it) } }
        device = null
        mixer = null
        pending = null
        framesWritten = 0
        previousHead = 0
        headWrap = 0
        positionBaseUs = 0
        seekTargetUs = 0
        durationUs = 0
        outputEnded = false
        needTimestamp = true
        invalidRoute = false
    }

    fun dispose() {
        revision++
        worker.post {
            closeSource()
            manager.removeOnPreferredMixerAttributesChangedListener(mixerListener)
            thread.quitSafely()
        }
    }
}
