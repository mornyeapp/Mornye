package com.zarz.mornye

import android.media.audiofx.AudioEffect
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.decoder.ffmpeg.FfmpegLibrary
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.embedding.engine.plugins.FlutterPlugin.FlutterPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.FutureTask
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sin
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Both engines use a real session effect. Inspect that session only. */
internal fun awaitSessionEffect(session: Int, expected: Boolean) {
    val deadline = SystemClock.elapsedRealtime() + 2000
    val effectType = AudioEffect.EFFECT_TYPE_DYNAMICS_PROCESSING.toString()
    val automation = InstrumentationRegistry.getInstrumentation().uiAutomation
    do {
        val output = automation.executeShellCommand("dumpsys media.audio_flinger")
        val dump = ParcelFileDescriptor.AutoCloseInputStream(output).bufferedReader().use { it.readText() }
        var inSession = false
        val present = dump.lineSequence().any { line ->
            if ("effects for session" in line) inSession = line.trimEnd().endsWith(" $session")
            if (line.startsWith("Output thread")) inSession = false
            inSession && line.contains(effectType, ignoreCase = true)
        }
        if (present == expected) return
        Thread.sleep(40)
    } while (SystemClock.elapsedRealtime() < deadline)
    fail("Expected session $session to have dynamics processing: $expected")
}

/** Drives the media3 channel the way the Dart deck does, with real audio. */
@RunWith(AndroidJUnit4::class)
class Media3PlayerPluginTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val codec = StandardMethodCodec.INSTANCE
    private val messenger = Messenger()
    private val plugin = Media3PlayerPlugin()
    private lateinit var binding: FlutterPluginBinding
    private val files = File(context.filesDir, "media3-test")

    private class Messenger : BinaryMessenger {
        val handlers = ConcurrentHashMap<String, BinaryMessenger.BinaryMessageHandler>()
        val events = LinkedBlockingQueue<Pair<String, Map<*, *>>>()
        @Volatile var offMain = false
        @Volatile var outputTrace = ""

        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            if (Looper.myLooper() != Looper.getMainLooper()) offMain = true
            if (handler == null) handlers.remove(channel) else handlers[channel] = handler
        }

        override fun send(channel: String, message: ByteBuffer?) {
            if (Looper.myLooper() != Looper.getMainLooper()) offMain = true
            if (message == null) return
            val value = runCatching {
                StandardMethodCodec.INSTANCE.decodeEnvelope(message.duplicate().apply { flip() })
            }.getOrNull()
            if (value is Map<*, *>) {
                val trace = value["message"] as? String
                if (trace?.startsWith("output ") == true && trace.contains(" Hz,")) outputTrace = trace
                events.add(channel to value)
            }
        }

        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {
            send(channel, message)
            callback?.reply(null)
        }
    }

    private inner class Reply : BinaryMessenger.BinaryReply {
        val done = CountDownLatch(1)
        var buffer: ByteBuffer? = null
        @Volatile var thread: Thread? = null

        override fun reply(buffer: ByteBuffer?) {
            thread = Thread.currentThread()
            this.buffer = buffer?.apply { flip() }
            done.countDown()
        }

        fun await(seconds: Long = 10): Reply {
            assertTrue("media3 command did not reply", done.await(seconds, TimeUnit.SECONDS))
            assertSame("Replies must arrive on the main thread", Looper.getMainLooper().thread, thread)
            return this
        }

        fun success(): Any? {
            await()
            return codec.decodeEnvelope(requireNotNull(buffer))
        }

        /** The error code, or a failure when the call succeeded. */
        fun failure(): Pair<String, Any?> {
            await()
            val error = runCatching { codec.decodeEnvelope(requireNotNull(buffer)) }.exceptionOrNull()
            val flutter = error as? io.flutter.plugin.common.FlutterException
                ?: throw AssertionError("Expected an error, got success")
            return flutter.code to flutter.details
        }
    }

    @Before fun attach() {
        files.deleteRecursively()
        files.mkdirs()
        binding = FlutterPluginBinding::class.java.constructors.single().newInstance(
            context, null, messenger, null, null, null, null,
        ) as FlutterPluginBinding
        instrumentation.runOnMainSync { plugin.onAttachedToEngine(binding) }
    }

    @After fun detach() {
        instrumentation.runOnMainSync { plugin.onDetachedFromEngine(binding) }
        files.deleteRecursively()
    }

    private fun call(method: String, arguments: Map<String, Any?> = emptyMap(), player: String = "a"): Reply {
        val reply = Reply()
        instrumentation.runOnMainSync { send(method, arguments, player, reply) }
        return reply
    }

    private fun send(method: String, arguments: Map<String, Any?>, player: String, reply: Reply) {
        val payload = codec.encodeMethodCall(MethodCall(method, mapOf("playerId" to player) + arguments))
        payload.flip()
        requireNotNull(messenger.handlers[CHANNEL]).onMessage(payload, reply)
    }

    private fun create(player: String = "a"): Int {
        val response = call("create", player = player).success() as Map<*, *>
        val listen = Reply()
        instrumentation.runOnMainSync {
            val handler = messenger.handlers["$CHANNEL/events/$player"]
            assertNotNull("create replied before its event channel was registered", handler)
            val payload = codec.encodeMethodCall(MethodCall("listen", null))
            payload.flip()
            handler!!.onMessage(payload, listen)
        }
        listen.await()
        return (response["audioSessionId"] as Number).toInt()
    }

    /** Waits for an event; [match] filters its fields. Other events are skipped. */
    private fun awaitEvent(name: String, player: String = "a", seconds: Long = 10, failOnError: Boolean = false, match: (Map<*, *>) -> Boolean = { true }): Map<*, *> {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds)
        while (true) {
            val remaining = deadline - System.nanoTime()
            if (remaining <= 0) fail("Missing media3 event $name")
            val polled = messenger.events.poll(remaining, TimeUnit.NANOSECONDS)
            assertNotNull("Missing media3 event $name", polled)
            val (channel, event) = polled!!
            Log.i(TAG, "event $channel $event")
            if (failOnError && channel == "$CHANNEL/events/$player" && event["event"] == "error") {
                fail("Media3 playback failed while waiting for $name: $event")
            }
            if (channel == "$CHANNEL/events/$player" && event["event"] == name && match(event)) return event
        }
    }

    private fun awaitState(state: String, player: String = "a") = awaitEvent("state", player) { it["state"] == state }

    private fun position(player: String = "a") = (call("getPosition", player = player).success() as Number).toLong()

    /** A quiet sine wave, as PCM WAV in app-private storage. */
    private fun wav(name: String, seconds: Double, rate: Int = 44100, bits: Int = 16): File {
        val channels = 2
        val frames = (seconds * rate).roundToInt()
        val bytesPerSample = bits / 8
        val data = frames * channels * bytesPerSample
        val buffer = ByteBuffer.allocate(44 + data).order(ByteOrder.LITTLE_ENDIAN)
        buffer.put("RIFF".toByteArray()).putInt(36 + data).put("WAVEfmt ".toByteArray())
        buffer.putInt(16).putShort(1).putShort(channels.toShort()).putInt(rate)
        buffer.putInt(rate * channels * bytesPerSample).putShort((channels * bytesPerSample).toShort())
        buffer.putShort(bits.toShort()).put("data".toByteArray()).putInt(data)
        val peak = (1 shl (bits - 1)) / 20
        for (frame in 0 until frames) {
            val sample = (peak * sin(2 * PI * 440 * frame / rate)).roundToInt()
            repeat(channels) {
                for (byte in 0 until bytesPerSample) buffer.put((sample shr (8 * byte)).toByte())
            }
        }
        return File(files, name).apply { writeBytes(buffer.array()) }
    }

    private fun setSource(file: File): Long? {
        val reply = call("setSource", mapOf("uri" to file.absolutePath, "isLocal" to true)).success() as Map<*, *>
        return (reply["durationMs"] as Number?)?.toLong()
    }

    @Test fun createRepliesWithASessionAndUnknownPlayersFail() {
        assertTrue(create() > 0)
        assertEquals("no_player", call("play", player = "missing").failure().first)
        assertFalse(messenger.offMain)
        call("dispose").success()
        call("dispose").success()
        assertEquals("no_player", call("play").failure().first)
    }

    @Test fun localFilePlaysSeeksPausesAndStops() {
        create()
        call("setVolume", mapOf("volume" to 0.2)).success()
        val duration = setSource(wav("local.wav", 3.0))
        assertEquals(3000.0, requireNotNull(duration).toDouble(), 30.0)
        assertEquals(duration, (call("getDuration").success() as Number).toLong())
        call("play").success()
        awaitState("playing")
        assertEquals(true, call("isPlaying").success())
        Thread.sleep(500)
        assertTrue("Position must advance", position() > 200)
        call("seek", mapOf("positionMs" to 2000)).success()
        assertEquals(2000.0, position().toDouble(), 100.0)
        call("pause").success()
        awaitState("paused")
        assertEquals(false, call("isPlaying").success())
        val paused = position()
        Thread.sleep(300)
        assertEquals(paused, position())
        call("play").success()
        awaitState("playing")
        call("stop").success()
        awaitState("stopped")
        assertEquals(0L, position())
        // The source stays loaded: play starts it again.
        call("play").success()
        awaitState("playing")
        awaitEvent("completed", seconds = 8)
        awaitState("completed")
        call("clearSource").success()
        assertNull(call("getDuration").success())
        assertFalse(messenger.offMain)
    }

    @Test fun bundledDolbyDecoderPlaysOriginalFile() {
        assertTrue(FfmpegLibrary.supportsFormat(MimeTypes.AUDIO_E_AC3_JOC))
        assertTrue(FfmpegLibrary.supportsFormat(MimeTypes.AUDIO_AC3))
        assertTrue(FfmpegLibrary.supportsFormat(MimeTypes.AUDIO_AC4))
        val arguments = InstrumentationRegistry.getArguments()
        val sample = arguments.getString("dolbySample")
        val file = if (sample != null) File(context.cacheDir, sample) else {
            encodeDolby("surround.m4a", "-f", "mp4", seconds = 2)
        }
        create()
        setSource(file)
        call("play").success()
        awaitState("playing")
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        while (position() <= 200 && System.nanoTime() < deadline) Thread.sleep(50)
        assertTrue("Dolby playback position must advance", position() > 200)
        awaitEvent("completed", seconds = 30, failOnError = true)
        arguments.getString("expectedOutputChannels")?.let { count ->
            assertTrue(messenger.outputTrace, messenger.outputTrace.contains(", $count ch,"))
        }
    }

    @Test fun rawDolbySeeksWhilePlayingAndPaused() {
        val sample = InstrumentationRegistry.getArguments().getString("dolbySeekSample")
        val file = if (sample != null) File(context.cacheDir, sample) else {
            encodeDolby("surround.eac3", "-f", "eac3")
        }
        create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        setSource(file)
        checkDolbySeeks()
    }

    @Test fun unindexedDolbyFragmentsSeekThroughDescriptor() {
        val file = encodeDolby(
            "surround.m4a", "-f", "mp4", "-movflags", "+delay_moov+default_base_moof+skip_trailer",
            "-frag_duration", "2000000",
        )
        create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { lease ->
            call("setSource", mapOf("uri" to "/proc/self/fd/${lease.fd}", "isLocal" to true)).success()
        }
        checkDolbySeeks()
    }

    @Test fun dolbySeeksPastTheFirstSegmentIndexes() {
        val file = encodeDolby(
            "segments.m4a", "-f", "mp4", "-movflags", "+delay_moov+default_base_moof+dash+skip_trailer",
            "-frag_duration", "2000000",
        )
        create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        setSource(file)
        checkDolbySeeks()
    }

    private fun encodeDolby(name: String, vararg muxer: String, seconds: Int = 90): File {
        val encoded = File(files, name)
        val result = NativeDownloadFinalizer.runFFmpegArguments(arrayOf(
            "-v", "error", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
            "-t", seconds.toString(), "-ac", "6", "-c:a", "eac3", *muxer, "-y", encoded.path,
        ))
        assertTrue(result.second, result.first)
        return encoded
    }

    private fun checkDolbySeeks() {
        fun expectPlaybackAfter(target: Long) {
            // Wait past the player's one second position extrapolation.
            val deadline = SystemClock.elapsedRealtime() + 5000
            while (position() < target + 1200 && SystemClock.elapsedRealtime() < deadline) Thread.sleep(50)
            val heard = position()
            assertTrue("Seek to $target ms landed at $heard ms", heard in target + 1000..target + 6500)
        }

        call("play").success()
        awaitState("playing")
        expectPlaybackAfter(0)
        // Beyond the local player's 50 second buffer.
        call("seek", mapOf("positionMs" to 75000)).success()
        expectPlaybackAfter(75000)
        call("pause").success()
        call("seek", mapOf("positionMs" to 8000)).success()
        Thread.sleep(350)
        assertEquals(8000.0, position().toDouble(), 180.0)
        call("play").success()
        expectPlaybackAfter(8000)
    }

    @Test fun bundledAlacDecoderPlaysAndSeeks() {
        assertTrue(FfmpegLibrary.supportsFormat(MimeTypes.AUDIO_ALAC))
        create()
        for (bits in listOf(16, 24)) {
            val source = wav("source-$bits.wav", 4.0, bits = bits)
            val encoded = File(files, "lossless-$bits.m4a")
            val result = NativeDownloadFinalizer.runFFmpegArguments(arrayOf(
                "-v", "error", "-i", source.path, "-c:a", "alac", "-sample_fmt",
                if (bits == 16) "s16p" else "s32p", "-y", encoded.path,
            ))
            assertTrue(result.second, result.first)
            assertEquals(4000.0, requireNotNull(setSource(encoded)).toDouble(), 50.0)
            call("play").success()
            awaitState("playing")
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
            while (position() <= 200 && System.nanoTime() < deadline) Thread.sleep(50)
            assertTrue("$bits-bit ALAC position must advance", position() > 200)
            call("seek", mapOf("positionMs" to 2500)).success()
            assertEquals(2500.0, position().toDouble(), 150.0)
            awaitEvent("completed", seconds = 6, failOnError = true)
        }
    }

    @Test fun descriptorLeasePlaysAndSeeksWithoutReopeningThePath() {
        create()
        call("setVolume", mapOf("volume" to 0.2)).success()
        val file = wav("lease.wav", 4.0, rate = 48000, bits = 24)
        val lease = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        val reply = call("setSource", mapOf("uri" to "/proc/self/fd/${lease.fd}", "isLocal" to true)).success()
        // Like the Dart caller: the lease closes once setSource replied.
        lease.close()
        assertEquals(4000.0, ((reply as Map<*, *>)["durationMs"] as Number).toDouble(), 30.0)
        call("play").success()
        awaitState("playing")
        Thread.sleep(1200)
        // Played samples are discarded, so a backward seek reopens the source.
        call("seek", mapOf("positionMs" to 100)).success()
        Thread.sleep(600)
        assertTrue("Playback must continue after reopening the descriptor", position() in 300..1500)
        call("seek", mapOf("positionMs" to 3000)).success()
        Thread.sleep(400)
        assertTrue(position() > 3100)
        call("seek", mapOf("positionMs" to 0)).success()
        Thread.sleep(400)
        assertTrue(position() in 100..1200)
        call("dispose").success()
    }

    @Test fun queuedItemPlaysGaplessly() {
        create()
        assertEquals(false, call("queueNext", mapOf("uri" to wav("orphan.wav", 0.5).absolutePath,
            "isLocal" to true, "volume" to 1.0)).success())
        call("setVolume", mapOf("volume" to 0.2)).success()
        setSource(wav("first.wav", 1.0))
        assertEquals(true, call("queueNext", mapOf("uri" to wav("unused.wav", 0.4).absolutePath,
            "isLocal" to true, "volume" to 0.1)).success())
        call("clearNext").success()
        val second = wav("second.wav", 1.5, rate = 48000)
        val lease = ParcelFileDescriptor.open(second, ParcelFileDescriptor.MODE_READ_ONLY)
        assertEquals(true, call("queueNext", mapOf("uri" to "/proc/self/fd/${lease.fd}",
            "isLocal" to true, "volume" to 0.15)).success())
        lease.close()
        call("play").success()
        awaitState("playing")
        awaitEvent("transition", seconds = 5)
        val duration = awaitEvent("duration", seconds = 5)
        assertEquals(1500.0, (duration["durationMs"] as Number).toDouble(), 30.0)
        assertTrue(position() < 1000)
        awaitEvent("completed", seconds = 5)
        awaitState("completed")
    }

    @Test fun brokenAndMissingSourcesFail() {
        create()
        val broken = File(files, "broken.flac").apply { writeBytes(ByteArray(64 * 1024) { (it * 31).toByte() }) }
        val (code, details) = call("setSource", mapOf("uri" to broken.absolutePath, "isLocal" to true)).failure()
        assertEquals("source_error", code)
        assertTrue(((details as Map<*, *>)["errorCode"] as String).startsWith("ERROR_CODE_"))
        Log.i(TAG, "broken file: $details")
        val missing = call("setSource", mapOf("uri" to File(files, "missing.flac").absolutePath, "isLocal" to true))
            .failure()
        assertEquals("source_error", missing.first)
        Log.i(TAG, "missing file: ${missing.second}")
        assertEquals("source_error", call("setSource", mapOf("uri" to "/proc/self/fd/99999", "isLocal" to true))
            .failure().first)
        // A good source still plays afterwards.
        setSource(wav("after.wav", 0.5))
        call("play").success()
        awaitState("playing")
    }

    @Test fun brokenQueuedItemFailsAfterTheCurrentOne() {
        create()
        call("setVolume", mapOf("volume" to 0.2)).success()
        setSource(wav("good.wav", 0.8))
        val broken = File(files, "broken.flac").apply { writeBytes(ByteArray(64 * 1024) { (it * 31).toByte() }) }
        assertEquals(true, call("queueNext", mapOf("uri" to broken.absolutePath, "isLocal" to true,
            "volume" to 0.2)).success())
        call("play").success()
        awaitState("playing")
        awaitEvent("transition", seconds = 5)
        val error = awaitEvent("error", seconds = 5)
        assertEquals(false, error["prepared"])
        assertEquals("Android could not open this audio source.", error["message"])
        assertEquals("ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED", error["errorCode"])
        awaitState("paused")
        assertNull(call("getDuration").success())
    }

    @Test fun newerSourceSupersedesAPreparingOne() {
        create()
        val first = Reply()
        val second = Reply()
        val firstFile = wav("one.wav", 1.0)
        val secondFile = wav("two.wav", 2.0)
        instrumentation.runOnMainSync {
            send("setSource", mapOf("uri" to firstFile.absolutePath, "isLocal" to true), "a", first)
            send("setSource", mapOf("uri" to secondFile.absolutePath, "isLocal" to true), "a", second)
        }
        assertEquals("superseded", first.failure().first)
        assertEquals(2000.0, ((second.success() as Map<*, *>)["durationMs"] as Number).toDouble(), 30.0)
        val third = Reply()
        val clear = Reply()
        instrumentation.runOnMainSync {
            send("setSource", mapOf("uri" to firstFile.absolutePath, "isLocal" to true), "a", third)
            send("clearSource", emptyMap(), "a", clear)
        }
        assertEquals("superseded", third.failure().first)
        clear.success()
    }

    @SdkSuppress(minSdkVersion = 28)
    @Test fun media3KeepsThePreampWhileRewindingAndReopeningTheOutput() {
        val session = create()
        fun field(owner: Any, name: String) =
            owner.javaClass.getDeclaredField(name).apply { isAccessible = true }.get(owner)
        val worker = field(plugin, "worker") as Handler
        fun volume(): Float {
            val read = FutureTask {
                val players = field(plugin, "players") as Map<*, *>
                (field(requireNotNull(players["a"]), "exo") as Player).volume
            }
            worker.post(read)
            return read.get(2, TimeUnit.SECONDS)
        }
        val preset = mapOf(
            "enabled" to true, "inputGain" to -24.0, "gains" to List(5) { 0.0 },
            "frequencies" to listOf(63.0, 250.0, 1000.0, 4000.0, 16000.0),
        )
        fun configure(settings: Map<String, Any?>) {
            call("setEqualizer", mapOf("configuration" to settings)).success()
        }
        call("setVolume", mapOf("volume" to 0.5)).success()
        configure(preset)
        val quiet = 0.5f * 0.06309573f
        assertEquals(quiet, volume(), 0.000001f)
        setSource(wav("rewind.wav", 8.0))
        call("play").success()
        awaitState("playing")
        awaitSessionEffect(session, false)
        call("seek", mapOf("positionMs" to 3000)).success()
        configure(preset + ("gains" to listOf(1.0, -2.0, 0.0, 0.0, 0.0)))
        awaitSessionEffect(session, true)
        for (target in listOf(2700, 2400, 2100)) {
            call("seek", mapOf("positionMs" to target)).success()
            assertEquals(quiet, volume(), 0.000001f)
        }
        call("pause").success()
        call("seek", mapOf("positionMs" to 1800)).success()
        call("play").success()
        awaitState("playing")
        assertEquals(quiet, volume(), 0.000001f)
        call("setVolume", mapOf("volume" to 0.25)).success()
        assertEquals(quiet / 2, volume(), 0.000001f)
        configure(mapOf("enabled" to false))
        assertEquals(0.25f, volume(), 0f)
    }

    @SdkSuppress(minSdkVersion = 28)
    @Test fun restoredEqualizerFollowsTheOutputAndFlatReleasesTheEffect() {
        val session = create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        val preset = mapOf(
            "enabled" to true, "gains" to listOf(1.0, -2.0, 0.0, 0.0, 0.0),
            "frequencies" to listOf(63.0, 250.0, 1000.0, 4000.0, 16000.0),
        )
        fun configure(settings: Map<String, Any?>) {
            assertNull(call("setEqualizer", mapOf("configuration" to settings)).success())
        }
        fun awaitEffect(expected: Boolean) = awaitSessionEffect(session, expected)

        configure(preset)
        awaitEffect(false)
        setSource(wav("saved-eq.wav", 10.0))
        call("play").success()
        awaitState("playing")
        awaitEffect(true)
        configure(preset + ("gains" to List(5) { 0.0 }))
        awaitEffect(false)
        configure(preset)
        awaitEffect(true)
        call("setSpatialAudio", mapOf("enabled" to false)).success()
        setSource(wav("reopened-eq.wav", 5.0, rate = 48000, bits = 24))
        call("play").success()
        awaitState("playing")
        awaitEffect(true)
        configure(mapOf("enabled" to false))
        awaitEffect(false)
    }

    @Test fun rateEqualizerAndHighResolutionOutput() {
        val session = create()
        call("setVolume", mapOf("volume" to 0.2)).success()
        setSource(wav("hires.wav", 6.0, rate = 96000, bits = 24))
        val equalizer = mapOf(
            "enabled" to true,
            "gains" to listOf(3.0, 0.0, -2.0, 0.0, 1.5),
            "frequencies" to listOf(60.0, 230.0, 910.0, 3600.0, 14000.0),
        )
        assertNull(call("setEqualizer", mapOf("configuration" to equalizer)).success())
        assertEquals("equalizer", call("setEqualizer", mapOf("configuration" to
            equalizer + ("gains" to listOf(0.0)))).failure().first)
        assertNull(call("setEqualizer", mapOf("configuration" to equalizer)).success())
        call("setPlaybackParameters", mapOf("speed" to 2.0, "pitch" to 1.0)).success()
        call("play").success()
        awaitState("playing")
        Thread.sleep(300)
        val start = position()
        val began = System.nanoTime()
        Thread.sleep(1500)
        val advanced = position() - start
        val elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - began)
        Log.i(TAG, "rate 2.0: advanced $advanced ms in $elapsed ms")
        assertEquals(2.0, advanced.toDouble() / elapsed, 0.25)
        val flinger = shell("dumpsys media.audio_flinger")
        val lines = flinger.lines().filter { line ->
            line.contains("Session") || line.contains(" $session ") || line.contains("Dynamics") ||
                line.contains("PCM_FLOAT") || line.contains("Format")
        }
        Log.i(TAG, "session $session audio_flinger:\n" + lines.joinToString("\n"))
        call("setPlaybackParameters", mapOf("speed" to 1.0, "pitch" to 1.0)).success()
        Thread.sleep(300)
        val again = position()
        Thread.sleep(1000)
        assertEquals(1000.0, (position() - again).toDouble(), 200.0)
        assertNull(call("setEqualizer", mapOf("configuration" to mapOf("enabled" to false))).success())
        assertEquals("invalid_argument", call("setPlaybackParameters", mapOf("speed" to 0.0)).failure().first)
    }

    @Test fun customParametricEqualizerPlaysWav() {
        playWithCustomEqualizer(wav("custom-eq.wav", 2.0))
    }

    @Test fun enablingCustomEqualizerWhilePlayingKeepsTheSongPlaying() {
        create()
        val source = wav("live-eq.wav", 4.0)
        call("setVolume", mapOf("volume" to 0.2)).success()
        setSource(source)
        call("play").success()
        awaitEvent("state", failOnError = true) { it["state"] == "playing" }
        Thread.sleep(250)
        assertNull(call("setEqualizer", mapOf("configuration" to customEqualizer())).success())
        awaitEvent("completed", seconds = 8, failOnError = true)
        awaitEvent("state", failOnError = true) { it["state"] == "completed" }
    }

    private fun flac(): File = File(files, "gapless-a.flac").apply {
        instrumentation.context.assets.open("gapless-a.flac").use { input ->
            outputStream().use { input.copyTo(it) }
        }
    }

    @OptIn(UnstableApi::class)
    @Test fun synchronousFlacSurvivesFourLiveFiltersAndASkip() {
        val song = MediaItem.fromUri(android.net.Uri.fromFile(flac()))
        val dsp = ParametricEqualizerDsp()
        val playing = CountDownLatch(1)
        val ended = CountDownLatch(1)
        lateinit var player: ExoPlayer
        instrumentation.runOnMainSync {
            val renderers = media3AudioRenderers(
                context, dsp, Media3PositionClock(), Media3Tuning(synchronousCodec = true),
            ) { false }
            player = ExoPlayer.Builder(context, renderers).build()
            player.addListener(object : Player.Listener {
                override fun onIsPlayingChanged(isPlaying: Boolean) {
                    if (isPlaying) playing.countDown()
                }

                override fun onPlaybackStateChanged(state: Int) {
                    if (state == Player.STATE_ENDED) ended.countDown()
                }
            })
            player.volume = 0f
            player.setMediaItems(listOf(song, song))
            player.prepare()
            player.play()
        }
        try {
            assertTrue("FLAC did not start", playing.await(5, TimeUnit.SECONDS))
            val settings = customEqualizer()
            val filters = settings["filters"] as List<*>
            for (count in 1..4) {
                dsp.configure(settings + ("filters" to filters.take(count)))
                Thread.sleep(80)
            }
            assertTrue(dsp.active)
            instrumentation.runOnMainSync { player.seekToNextMediaItem() }
            assertTrue("Second FLAC did not finish", ended.await(7, TimeUnit.SECONDS))
            instrumentation.runOnMainSync {
                assertNull(player.playerError)
                assertEquals(1, player.currentMediaItemIndex)
            }
        } finally {
            instrumentation.runOnMainSync { player.release() }
        }
    }

    @OptIn(UnstableApi::class)
    @Test fun mixerConversionForgetsAudioBeforeASeekAndDrainsTheLastBlock() {
        val tuning = Media3Tuning()
        val processor = MixerRateProcessor(tuning)
        val source = AudioProcessor.AudioFormat(96000, 2, C.ENCODING_PCM_16BIT)
        try {
            assertEquals(AudioProcessor.AudioFormat.NOT_SET, processor.configure(source))
            tuning.compatibility = true
            assertEquals(48000, processor.configure(source).sampleRate)
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
            val bytes = 9600 * source.bytesPerFrame
            val before = ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder())
            while (before.hasRemaining()) before.putShort(10000)
            before.flip()
            processor.queueInput(before)
            processor.flush(AudioProcessor.StreamMetadata.DEFAULT)
            processor.queueInput(ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder()))
            processor.queueEndOfStream()
            // Only silence and 16-bit dither may follow the seek.
            val block = processor.output
            assertEquals(bytes / 2, block.remaining())
            while (block.hasRemaining()) assertTrue(block.short.toInt() in -2..2)
            assertFalse(processor.isEnded)
            val tail = processor.output
            assertTrue(tail.hasRemaining())
            while (tail.hasRemaining()) assertTrue(tail.short.toInt() in -2..2)
            assertTrue(processor.isEnded)
        } finally { processor.reset() }
    }

    @Test fun mixerRetryUsesBundledFlacAndRestoresTheNextOutput() {
        assertTrue(FfmpegLibrary.supportsFormat(MimeTypes.AUDIO_FLAC))
        create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        call("setOutput", mapOf("bits" to 32, "bufferMs" to 250)).success()
        val formats = listOf(
            Triple(16, 44100, 44100),
            Triple(24, 96000, 48000),
            Triple(24, 176400, 44100),
            Triple(24, 192000, 48000),
        )
        for ((bits, rate, output) in formats) {
            val source = wav("input-$rate.wav", 3.0, rate, bits)
            val encoded = File(files, "retry-$rate.flac")
            val result = NativeDownloadFinalizer.runFFmpegArguments(arrayOf(
                "-v", "error", "-i", source.path, "-c:a", "flac", "-y", encoded.path,
            ))
            assertTrue(result.second, result.first)
            messenger.outputTrace = ""
            call("setSource", mapOf(
                "uri" to encoded.path, "isLocal" to true, "compatibility" to true,
            )).success()
            call("play").success()
            awaitEvent("trace", failOnError = true) {
                val message = it["message"].toString()
                message.startsWith("decoder ffmpeg") && message.endsWith("-flac")
            }
            awaitEvent("state", failOnError = true) { it["state"] == "playing" }
            call("seek", mapOf("positionMs" to 1500)).success()
            assertEquals(1500.0, position().toDouble(), 200.0)
            awaitEvent("completed", seconds = 6, failOnError = true)
            assertTrue(messenger.outputTrace, messenger.outputTrace.startsWith("output 16-bit $output Hz"))
        }
        messenger.outputTrace = ""
        setSource(wav("ordinary.wav", 1.0, rate = 48000, bits = 24))
        call("play").success()
        awaitEvent("completed", seconds = 5, failOnError = true)
        assertTrue(messenger.outputTrace, messenger.outputTrace.startsWith("output float 48000 Hz"))
    }

    @Test fun seekingNearTheEndOfFlacDrainsAndCanPlayAgain() {
        create()
        call("setVolume", mapOf("volume" to 0.0)).success()
        val duration = requireNotNull(setSource(flac()))
        repeat(3) {
            call("play").success()
            awaitEvent("state", failOnError = true) { it["state"] == "playing" }
            call("seek", mapOf("positionMs" to duration - 200)).success()
            awaitEvent("completed", seconds = 5, failOnError = true)
            awaitEvent("state", failOnError = true) { it["state"] == "completed" }
        }
    }

    @Test fun customParametricEqualizerPlaysFlac() {
        playWithCustomEqualizer(flac())
    }

    private fun customEqualizer(): Map<String, Any?> {
        val frequencies = listOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 6000.0, 8000.0, 16000.0)
        val gains = listOf(1.8, -0.6, 0.7, -1.3, 1.0, -1.6, 2.4, -0.9, 0.6, -1.2, 1.4)
        val filters = frequencies.mapIndexed { i, frequency ->
            val type = when (i) {
                0 -> "lowshelf"
                frequencies.lastIndex -> "highshelf"
                else -> "peak"
            }
            mapOf("type" to type, "frequency" to frequency, "gain" to gains[i], "q" to 0.707)
        }
        return mapOf(
            "enabled" to true, "inputGain" to -2.4, "filters" to filters,
            "gains" to List(5) { 0.0 }, "frequencies" to listOf(60.0, 230.0, 910.0, 3600.0, 14000.0),
        )
    }

    private fun playWithCustomEqualizer(source: File) {
        assertTrue(create() > 0)
        assertNull(call("setEqualizer", mapOf("configuration" to customEqualizer())).success())
        call("setVolume", mapOf("volume" to 0.2)).success()
        assertEquals(2000.0, requireNotNull(setSource(source)).toDouble(), 30.0)
        call("play").success()
        awaitEvent("state", failOnError = true) { it["state"] == "playing" }
        val start = position()
        Thread.sleep(400)
        assertTrue("Playback position must advance with the custom EQ enabled", position() > start + 150)
        awaitEvent("completed", seconds = 6, failOnError = true)
        awaitEvent("state", failOnError = true) { it["state"] == "completed" }
    }

    @OptIn(UnstableApi::class)
    @Test fun enablingCustomEqualizerDuringPartialPassthroughFinishesTheSameBuffer() {
        val main = Handler(Looper.getMainLooper())
        fun <T> onAudioThread(action: () -> T): T {
            val task = FutureTask<T> { action() }
            main.post(task)
            return task.get(5, TimeUnit.SECONDS)
        }
        val rate = 48000
        val frames = rate / 5
        val pcm = ByteBuffer.allocateDirect(frames * 2 * 4).order(ByteOrder.LITTLE_ENDIAN)
        repeat(frames) { frame ->
            val sample = (0.02 * sin(2 * PI * 440 * frame / rate)).toFloat()
            pcm.putFloat(sample).putFloat(sample)
        }
        pcm.flip()
        val dsp = ParametricEqualizerDsp()
        val sink = onAudioThread {
            val real = DefaultAudioSink.Builder(context).setEnableFloatOutput(true).build()
            ParametricEqualizerSink(real, dsp)
        }
        try {
            onAudioThread {
                sink.setListener(object : AudioSink.Listener {
                    override fun onPositionDiscontinuity() {}
                    override fun onUnderrun(bufferSize: Int, bufferSizeMs: Long, elapsedSinceLastFeedMs: Long) {}
                    override fun onSkipSilenceEnabledChanged(skipSilenceEnabled: Boolean) {}
                })
                val format = Format.Builder().setSampleMimeType(MimeTypes.AUDIO_RAW)
                    .setSampleRate(rate).setChannelCount(2).setPcmEncoding(C.ENCODING_PCM_FLOAT).build()
                sink.configure(AudioSink.AudioSinkConfig.Builder(format).setPreferredBufferSizeOverride(32768).build())
                sink.pause()
            }
            // A processor can take an entire packet while AudioTrack is full.
            // A false return for the next packet requires retrying that object
            // even when none of its bytes have been consumed yet.
            val fillDeadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
            var ptsUs = 0L
            var buffer = pcm.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)
            while (onAudioThread { sink.handleBuffer(buffer, ptsUs, 1) }) {
                assertFalse("Accepted packet still has PCM", buffer.hasRemaining())
                ptsUs += frames * 1_000_000L / rate
                assertTrue("Paused sink did not backpressure within four seconds of PCM",
                    ptsUs < 4_000_000 && System.nanoTime() < fillDeadline)
                buffer = pcm.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)
            }
            assertTrue("Backpressure must follow a real write", ptsUs > 0 || buffer.position() > 0)
            assertTrue("Retry must still have PCM", buffer.hasRemaining())
            Log.i(TAG, "Paused sink needs a retry at ${ptsUs}us, byte ${buffer.position()} of ${buffer.limit()}")
            onAudioThread {
                dsp.configure(customEqualizer())
                sink.play()
            }
            val drainDeadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(8)
            while (!onAudioThread { sink.handleBuffer(buffer, ptsUs, 1) }) {
                assertTrue("EQ retry did not finish", System.nanoTime() < drainDeadline)
                Thread.sleep(10)
            }
            assertEquals(buffer.limit(), buffer.position())
            while (!onAudioThread { sink.playToEndOfStream(); sink.isEnded }) {
                assertTrue("AudioTrack did not drain to the end", System.nanoTime() < drainDeadline)
                Thread.sleep(10)
            }
        } finally {
            onAudioThread { sink.release() }
        }
    }

    @Test fun twentyFourBitFlacDecodes() {
        create()
        val flac = File(files, "pcm24.flac")
        InstrumentationRegistry.getInstrumentation().context.assets.open("pcm24-pattern.flac").use { input ->
            flac.outputStream().use { input.copyTo(it) }
        }
        val duration = requireNotNull(setSource(flac))
        assertEquals(100.0, duration.toDouble(), 20.0)
        call("setVolume", mapOf("volume" to 0.0)).success()
        call("play").success()
        awaitEvent("completed", seconds = 5)
    }

    private fun shell(command: String): String {
        val output = instrumentation.uiAutomation.executeShellCommand(command)
        return FileInputStream(output.fileDescriptor).use { it.readBytes().decodeToString() }.also { output.close() }
    }

    private companion object {
        const val TAG = "Media3Test"
        const val CHANNEL = "com.zarz.mornye/media3_player"
    }
}
