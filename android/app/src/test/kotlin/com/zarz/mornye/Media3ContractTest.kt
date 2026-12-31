package com.zarz.mornye

import androidx.media3.common.C
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

class Media3ContractTest {
    @Test
    fun classifiesEveryContractUriForm() {
        assertEquals(Media3SourceKind.Descriptor(42), Media3SourceKind.classify("/proc/self/fd/42", true))
        // Only local leases are duplicated; otherwise the path is a plain file.
        assertEquals(Media3SourceKind.File("/proc/self/fd/42"), Media3SourceKind.classify("/proc/self/fd/42", false))
        assertEquals(Media3SourceKind.File("/proc/self/fd/x"), Media3SourceKind.classify("/proc/self/fd/x", true))
        assertEquals(Media3SourceKind.File("/proc/self/fd/-1"), Media3SourceKind.classify("/proc/self/fd/-1", true))
        assertEquals(
            Media3SourceKind.File("/storage/emulated/0/Music/a b.flac"),
            Media3SourceKind.classify("/storage/emulated/0/Music/a b.flac", true),
        )
        assertEquals(
            Media3SourceKind.Local("content://media/external/audio/1", "content"),
            Media3SourceKind.classify("content://media/external/audio/1", true),
        )
        assertEquals(Media3SourceKind.Local("file:///a.mp3", "file"), Media3SourceKind.classify("file:///a.mp3", true))
        assertEquals(
            Media3SourceKind.Network("http://127.0.0.1:4000/token", "http"),
            Media3SourceKind.classify("http://127.0.0.1:4000/token", false),
        )
        assertEquals(
            Media3SourceKind.Network("HTTPS://example.com/a.flac", "https"),
            Media3SourceKind.classify("HTTPS://example.com/a.flac", false),
        )
        assertNull(Media3SourceKind.classify("", true))
        assertNull(Media3SourceKind.classify("ftp://example.com/a.mp3", false))
        assertNull(Media3SourceKind.classify("relative/a.mp3", true))
    }

    @Test
    fun logLabelsNeverCarryThePathOrUrl() {
        val sources = listOf(
            "/proc/self/fd/9" to true,
            "/storage/emulated/0/Music/secret.flac" to true,
            "content://provider/document/secret" to true,
            "https://example.com/stream?token=secret" to false,
        )
        val labels = sources.map { (uri, local) -> requireNotNull(Media3SourceKind.classify(uri, local)).label }
        assertEquals(listOf("fd", "file", "content", "https"), labels)
    }

    @Test
    fun errorPayloadsFollowTheContract() {
        assertEquals(mapOf("errorCode" to "ERROR_CODE_IO_FILE_NOT_FOUND"),
            Media3Errors.sourceDetails("ERROR_CODE_IO_FILE_NOT_FOUND"))
        assertEquals(
            mapOf(
                "event" to "error",
                "message" to "Android could not play this audio.",
                "errorCode" to "ERROR_CODE_DECODING_FAILED",
                "prepared" to true,
            ),
            Media3Errors.errorEvent("ERROR_CODE_DECODING_FAILED", true),
        )
        assertEquals(
            mapOf(
                "event" to "error",
                "message" to "Android could not open this audio source.",
                "errorCode" to "ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED",
                "prepared" to false,
            ),
            Media3Errors.errorEvent("ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED", false),
        )
        assertEquals("no_player", Media3Errors.NO_PLAYER)
        assertEquals("superseded", Media3Errors.SUPERSEDED)
        assertEquals("source_error", Media3Errors.SOURCE_ERROR)
        assertEquals("equalizer", Media3Errors.EQUALIZER)
    }

    @Test
    fun diagnosticIncludesCauseLocationsWithoutSourceDetails() {
        val cause = IOException("https://example.com/audio?token=secret").apply {
            stackTrace = arrayOf(
                StackTraceElement("example.Assertions", "check", "Assertions.java", 7),
                StackTraceElement("example.DataSource", "open", "/private/audio.flac", 17),
                StackTraceElement("example.Loader", "load", "Loader.java", 48),
            )
        }
        val error = IllegalStateException("content://provider/private/audio", cause).apply {
            stackTrace = arrayOf(StackTraceElement("example.Player", "prepare", "Player.java", -1))
        }
        assertEquals(
            "java.lang.IllegalStateException at example.Player.prepare caused by java.io.IOException " +
                "at example.Assertions.check:7 at example.DataSource.open:17",
            Media3Errors.diagnostic(error),
        )
    }

    private fun state(
        hasItem: Boolean = true,
        idle: Boolean = false,
        ended: Boolean = false,
        playWhenReady: Boolean = false,
        isPlaying: Boolean = false,
        stopped: Boolean = false,
    ) = Media3Transport.state(hasItem, idle, ended, playWhenReady, isPlaying, stopped)

    @Test
    fun transportStateMirrorsActualPlayback() {
        assertEquals("stopped", state(hasItem = false, playWhenReady = true))
        assertEquals("completed", state(ended = true, stopped = true))
        assertEquals("playing", state(playWhenReady = true, isPlaying = true))
        assertEquals("stopped", state(stopped = true))
        assertEquals("paused", state())
        // Error leaves the player idle and paused.
        assertEquals("paused", state(idle = true))
        assertEquals("paused", state(idle = true, playWhenReady = true))
        // Buffering or suppressed while asked to play: keep the last state.
        assertNull(state(playWhenReady = true))
    }

    @Test
    fun queueKeepsCurrentAndOneQueuedItem() {
        val queue = Media3Queue<String> { it }
        assertNull(queue.queueNext("orphan"))
        assertEquals(0, queue.size)
        assertEquals(emptyList<String>(), queue.replace("a"))
        assertEquals(emptyList<String>(), queue.queueNext("b"))
        assertEquals("a", queue.current)
        assertEquals("b", queue.next)
        // A newer queued item replaces the earlier one.
        assertEquals(listOf("b"), queue.queueNext("c"))
        assertEquals(listOf("a", "c"), listOf(queue.current, queue.next))
        assertNull(queue.advanceTo("unknown"))
        assertEquals(listOf("a"), queue.advanceTo("c"))
        assertEquals("c", queue.current)
        assertNull(queue.next)
        assertEquals(emptyList<String>(), queue.advanceTo("c"))
        assertEquals(emptyList<String>(), queue.clearNext())
        queue.queueNext("d")
        assertEquals(listOf("d"), queue.clearNext())
        queue.queueNext("e")
        assertEquals(listOf("c", "e"), queue.replace("f"))
        assertEquals(listOf("f"), queue.clear())
        assertNull(queue.current)
        assertTrue(queue.clear().isEmpty())
    }

    @Test
    fun onlyAffectedGalaxyA11ProcessesUseSynchronousAudioCodecs() {
        fun synchronous(sdk: Int, model: String, is64Bit: Boolean = false, maker: String = "samsung") =
            Media3Decoding.requiresSynchronousCodec(sdk, maker, model, is64Bit)

        assertTrue(synchronous(31, "SM-A115F"))
        assertTrue(synchronous(32, "sm-a115m", maker = "Samsung"))
        assertEquals(false, synchronous(31, "SM-A115F", is64Bit = true))
        assertEquals(false, synchronous(30, "SM-A115F"))
        assertEquals(false, synchronous(33, "SM-A115F"))
        assertEquals(false, synchronous(31, "SM-A115F", maker = "other"))
        assertEquals(false, synchronous(31, "SM-A245F"))
    }

    @Test
    fun aChosenDepthGoesForEverySong() {
        fun sixteen(bits: Int?, chosen: Int, skipSilence: Boolean = false) =
            Media3Decoding.sixteenBit("audio/flac", bits, skipSilence, chosen)
        assertTrue(sixteen(24, chosen = 16))
        assertEquals(false, sixteen(16, chosen = 32))
        // Skipping silence knows 16-bit only.
        assertTrue(sixteen(16, chosen = 32, skipSilence = true))
        assertTrue(sixteen(16, chosen = 0))
    }

    @Test
    fun aChosenBufferIsWholeFramesAndNeverTooSmall() {
        assertEquals(44_100, Media3Decoding.bufferBytes(250, 44_100, 4, 1_000))
        assertEquals(20_004, Media3Decoding.bufferBytes(1, 44_100, 4, 20_001))
        assertEquals(0, Media3Decoding.bufferBytes(333, 44_100, 8, 100) % 8)
    }

    @Test
    fun onlySongsThatCanHoldMoreThanSixteenBitsDecodeAsFloat() {
        fun sixteen(mime: String?, bits: Int?, skipSilence: Boolean = false) =
            Media3Decoding.sixteenBit(mime, bits, skipSilence)

        // Lossy codecs, whose vendor decoders are the ones other players use.
        for (mime in listOf("audio/mpeg", "audio/mp4a-latm", "audio/opus", "audio/vorbis", "AUDIO/MPEG")) {
            assertTrue(mime, sixteen(mime, null))
        }
        // A lossless file follows its stated depth.
        assertTrue(sixteen("audio/flac", 16))
        assertTrue(sixteen("audio/alac", 16))
        assertEquals(false, sixteen("audio/flac", 24))
        assertEquals(false, sixteen("audio/alac", 32))
        // Without a stated depth it may be high resolution: float stays.
        assertEquals(false, sixteen("audio/flac", null))
        assertEquals(false, sixteen(null, null))
        // Skip silence needs 16-bit whatever the song.
        assertTrue(sixteen("audio/flac", 24, skipSilence = true))

        assertEquals("float", Media3Decoding.encodingName(32, float = true))
        assertEquals("24-bit", Media3Decoding.encodingName(24, float = false))
        assertEquals("unknown", Media3Decoding.encodingName(null, float = false))
    }

    @Test
    fun theHeardPositionAddsTheTimeSinceTheLastRefresh() {
        fun heard(refreshed: Long, age: Long, playing: Boolean = true, speed: Float = 1f, duration: Long = 200_000) =
            Media3Position.heard(refreshed, playing, age, speed, duration)

        // The playback thread slept 600 ms since it refreshed the position.
        assertEquals(60_600L, heard(60_000, 600))
        assertEquals(61_200L, heard(60_000, 600, speed = 2f))
        assertEquals(60_000L, heard(60_000, 0))
        // Paused or buffering: nothing has played since.
        assertEquals(60_000L, heard(60_000, 600, playing = false))
        // An older refresh is not the audio clock's, and a clock set back is ignored.
        assertEquals(60_000L, heard(60_000, Media3Position.MAX_AGE_MS + 1))
        assertEquals(60_000L, heard(60_000, -5))
        // Never past the end, never negative, and an unknown duration does not cap.
        assertEquals(200_000L, heard(199_800, 600))
        assertEquals(60_600L, heard(60_000, 600, duration = -1))
        assertEquals(300L, heard(-40, 300))
    }

    @Test
    fun spatialAudioMapsToTheSpatializationBehavior() {
        val on = media3AudioAttributes(true)
        val off = media3AudioAttributes(false)
        assertEquals(C.SPATIALIZATION_BEHAVIOR_AUTO, on.spatializationBehavior)
        assertEquals(C.SPATIALIZATION_BEHAVIOR_NEVER, off.spatializationBehavior)
        for (attributes in listOf(on, off)) {
            assertEquals(C.USAGE_MEDIA, attributes.usage)
            assertEquals(C.AUDIO_CONTENT_TYPE_MUSIC, attributes.contentType)
        }
    }
}
