@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.decoder.DecoderInputBuffer
import androidx.media3.exoplayer.BaseRenderer
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.RendererCapabilities
import androidx.media3.exoplayer.RenderersFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Check the actual compressed packets on devices without an AC-4 decoder. */
@RunWith(AndroidJUnit4::class)
class Media3Ac4SeekTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    private data class Packet(val timeMs: Long, val marker: Byte)

    private class PacketReader : BaseRenderer(C.TRACK_TYPE_AUDIO) {
        private val buffer = DecoderInputBuffer(DecoderInputBuffer.BUFFER_REPLACEMENT_MODE_NORMAL)
        private var waiting = true
        val packets = LinkedBlockingQueue<Packet>()

        override fun getName() = "AC-4 packet reader"
        override fun supportsFormat(format: Format) = RendererCapabilities.create(
            if (format.sampleMimeType == MimeTypes.AUDIO_AC4) C.FORMAT_HANDLED else C.FORMAT_UNSUPPORTED_TYPE,
        )
        override fun isReady() = !waiting
        override fun isEnded() = false
        override fun onPositionReset(positionUs: Long, joining: Boolean, sampleStreamIsResetToKeyFrame: Boolean) {
            waiting = true
        }

        override fun render(positionUs: Long, elapsedRealtimeUs: Long) {
            if (!waiting) return
            buffer.clear()
            if (readSource(formatHolder, buffer, 0) == C.RESULT_BUFFER_READ && !buffer.isEndOfStream) {
                val data = requireNotNull(buffer.data)
                packets.add(Packet((buffer.timeUs - streamOffsetUs) / 1000, data.get(data.position() - 1)))
                waiting = false
            }
        }
    }

    // AC40 sync frames at 48 kHz, 25 fps. Vary the frame length and mark
    // the payload so a wrong byte offset with the right timestamp fails.
    private fun ac4Frames(): File =
        File.createTempFile("frames", ".ac4", context.cacheDir).apply {
            outputStream().buffered().use { out ->
                repeat(2400) { i ->
                    val size = 124 + i % 2
                    out.write(byteArrayOf(
                        0xac.toByte(), 0x40, 0, size.toByte(),
                        (i shr 4).toByte(), ((i shl 4) or 4).toByte(), 0xa0.toByte(),
                    ))
                    out.write(ByteArray(size - 4))
                    out.write(i)
                }
            }
        }

    @Test fun seeksToAc4Packets() {
        val sample = InstrumentationRegistry.getArguments().getString("ac4Sample")
        val file = if (sample != null) File(context.cacheDir, sample) else ac4Frames()
        val reader = PacketReader()
        lateinit var player: ExoPlayer
        try {
            instrumentation.runOnMainSync {
                val factory = RenderersFactory { _, _, _, _, _ -> arrayOf(reader) }
                player = ExoPlayer.Builder(context, factory).build()
                val source = Media3SourceFactory(context).build(Media3SourceKind.File(file.path), "ac4") {}
                player.setMediaSource(source.source)
                player.prepare()
            }
            for (target in listOf(0L, 75000L, 8000L, 72000L, 1200L)) {
                if (target != 0L) instrumentation.runOnMainSync { player.seekTo(target) }
                val packet = reader.packets.poll(5, TimeUnit.SECONDS) ?: error("No packet after seek to $target ms")
                assertTrue("Expected $target ms, got $packet", packet.timeMs in target - 50..target + 50)
                if (sample == null) assertEquals((target / 40).toByte(), packet.marker)
            }
        } finally {
            instrumentation.runOnMainSync { player.release() }
            if (sample == null) file.delete()
        }
    }
}
