package com.zarz.mornye

import androidx.media3.common.C
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ParametricEqualizerTest {
    private fun configuration(
        filters: List<Map<String, Any?>>?,
        inputGain: Double = 0.0,
    ): Map<String, Any?> = mapOf(
        "enabled" to true, "inputGain" to inputGain, "filters" to filters,
        "gains" to List(5) { 0.0 }, "frequencies" to listOf(63.0, 250.0, 1000.0, 4000.0, 16000.0),
    )

    private fun filter(type: String, frequency: Double, gain: Double, q: Double) =
        mapOf("type" to type, "frequency" to frequency, "gain" to gain, "q" to q)

    private fun floats(samples: FloatArray): ByteBuffer =
        ByteBuffer.allocateDirect(samples.size * 4).order(ByteOrder.nativeOrder()).apply {
            samples.forEach { putFloat(it) }
            flip()
        }

    /** Gain in dB of [dsp] for a mono sine at [hz], measured once it settled. */
    private fun gainAt(dsp: ParametricEqualizerDsp, hz: Double, rate: Int = 48000): Double {
        dsp.prepare(rate, 1)
        val input = FloatArray(rate) { (0.25 * sin(2 * PI * hz * it / rate)).toFloat() }
        val output = ByteBuffer.allocateDirect(input.size * 4).order(ByteOrder.nativeOrder())
        assertTrue(dsp.process(floats(input), output, C.ENCODING_PCM_FLOAT))
        output.flip()
        var sum = 0.0
        for (index in rate / 2 until rate) {
            val value = output.getFloat(index * 4).toDouble()
            sum += value * value
        }
        return 20 * log10(sqrt(sum / (rate / 2)) / (0.25 / sqrt(2.0)))
    }

    @Test
    fun graphicAndDisabledConfigurationsHaveNoFilters() {
        assertNull(ParametricFilter.parse(mapOf("enabled" to false, "filters" to emptyList<Any>())))
        assertNull(ParametricFilter.parse(mapOf("enabled" to true, "filters" to null)))
        assertNull(ParametricFilter.parse(mapOf("enabled" to true)))
        assertEquals(0, ParametricFilter.parse(configuration(emptyList()))!!.size)
    }

    @Test
    fun onlyNeutralSettingsCanSkipTheAndroidEffect() {
        val dsp = ParametricEqualizerDsp()
        val flat = configuration(null)
        assertNull(dsp.configure(flat))
        assertTrue(dsp.active)
        assertNull(dsp.configure(flat + ("limiter" to false)))
        assertFalse(dsp.active)
        for (change in listOf(
            "gains" to listOf(0.0, 0.0, 0.5, 0.0, 0.0),
            "balance" to 0.3, "compressor" to true, "inputGain" to -2.0, "boostGain" to 3.5,
        )) {
            assertTrue(change.first, dsp.configure(flat + change) != null)
            assertFalse(dsp.active)
        }
        val corrected = configuration(listOf(filter("peak", 3000.0, 5.0, 1.0)), -1.5)
        val effect = requireNotNull(dsp.configure(corrected + ("boostGain" to 3.5)))
        assertEquals(3.5f, effect.inputGain, 0f)
        assertEquals(0.0, gainAt(dsp, 3000.0), 0.02)
        assertNull(dsp.configure(mapOf("enabled" to false)))
        assertFalse(dsp.active)
    }

    @Test
    fun flatIsUnityForStereoAndSpatialPcmBelowTheCeiling() {
        val dsp = ParametricEqualizerDsp()
        assertNull(dsp.configure(configuration(null)))
        for (channels in listOf(2, 12)) {
            dsp.prepare(44100, channels)
            for ((encoding, width) in listOf(
                C.ENCODING_PCM_16BIT to 2, C.ENCODING_PCM_24BIT to 3,
                C.ENCODING_PCM_32BIT to 4, C.ENCODING_PCM_FLOAT to 4,
            )) {
                val input = ByteBuffer.allocateDirect(256 * channels * width).order(ByteOrder.LITTLE_ENDIAN)
                val output = ByteBuffer.allocateDirect(input.capacity()).order(input.order())
                repeat(256 * channels) { i ->
                    val value = 0.9 * sin(i * 0.13)
                    if (encoding == C.ENCODING_PCM_FLOAT) {
                        input.putFloat(value.toFloat())
                    } else {
                        val sample = (value * (1L shl (8 * width - 1))).toLong()
                        repeat(width) { input.put((sample shr (8 * it)).toByte()) }
                    }
                }
                input.flip()
                assertTrue(dsp.process(input, output, encoding))
                assertFalse(input.hasRemaining())
                assertEquals("encoding $encoding, $channels channels", input.rewind(), output.flip())
            }
        }
    }

    @Test
    fun flatLimiterLinksChannelsReleasesAndResetsAfterSeek() {
        val dsp = ParametricEqualizerDsp()
        dsp.configure(configuration(emptyList()))
        dsp.prepare(48000, 2)
        fun process(vararg samples: Float): ByteBuffer {
            val output = ByteBuffer.allocateDirect(samples.size * 4).order(ByteOrder.nativeOrder())
            assertTrue(dsp.process(floats(samples), output, C.ENCODING_PCM_FLOAT))
            output.flip()
            return output
        }
        val ceiling = 10.0.pow(-0.5 / 20).toFloat()
        val peak = process(0.5f, -1f, 0f, 0.5f)
        assertEquals(ceiling / 2, peak.float, 1e-6f)
        assertEquals(-ceiling, peak.float, 1e-6f)
        assertEquals(0f, peak.float, 0f)
        val recovering = peak.float
        assertTrue(recovering > ceiling / 2 && recovering < 0.5f)
        assertTrue(process(0.5f, 0f).float > recovering)
        dsp.reset()
        assertEquals(0.5f, process(0.5f, 0f).float, 0f)
        assertEquals(0f, process(Float.NaN, Float.POSITIVE_INFINITY).float, 0f)
        process(1f, 0f)
        dsp.disable()
        dsp.configure(configuration(null))
        assertEquals(0.5f, process(0.5f, 0f).float, 0f)
    }

    @Test
    fun rejectsFiltersOutOfRange() {
        for (bad in listOf(
            filter("notch", 1000.0, 3.0, 1.0),
            filter("peak", 0.0, 3.0, 1.0),
            filter("peak", 1000.0, 30.0, 1.0),
            filter("peak", 1000.0, 3.0, 0.0),
            filter("peak", Double.NaN, 3.0, 1.0),
        )) {
            assertThrows(RuntimeException::class.java) { ParametricFilter.parse(configuration(listOf(bad))) }
        }
        assertThrows(RuntimeException::class.java) {
            ParametricFilter.parse(configuration(List(33) { filter("peak", 1000.0, 1.0, 1.0) }))
        }
    }

    @Test
    fun peakCoefficientsAreTheCookbookSection() {
        val rate = 48000.0
        val w = 2 * PI * 1000 / rate
        val a = Math.pow(10.0, 6.0 / 40)
        val alpha = sin(w) / (2 * 1.4)
        val a0 = 1 + alpha / a
        val got = ParametricFilter("peak", 1000.0, 6.0, 1.4).coefficients(rate)
        val want = doubleArrayOf(
            (1 + alpha * a) / a0, -2 * cos(w) / a0, (1 - alpha * a) / a0, -2 * cos(w) / a0, (1 - alpha / a) / a0,
        )
        for (index in want.indices) assertEquals(want[index], got[index], 1e-12)
    }

    @Test
    fun filtersReachTheirGainWhereTheyShould() {
        val dsp = ParametricEqualizerDsp()
        dsp.configure(configuration(listOf(filter("peak", 1000.0, 6.0, 1.4))))
        assertEquals(6.0, gainAt(dsp, 1000.0), 0.02)
        assertEquals(0.0, gainAt(dsp, 60.0), 0.05)
        assertEquals(0.0, gainAt(dsp, 15000.0), 0.05)

        dsp.configure(configuration(listOf(filter("lowshelf", 200.0, -5.0, 0.707))))
        assertEquals(-5.0, gainAt(dsp, 30.0), 0.05)
        assertEquals(-2.5, gainAt(dsp, 200.0), 0.05)
        assertEquals(0.0, gainAt(dsp, 5000.0), 0.02)

        dsp.configure(configuration(listOf(filter("highshelf", 4000.0, 4.0, 0.707))))
        assertEquals(0.0, gainAt(dsp, 100.0), 0.02)
        assertEquals(2.0, gainAt(dsp, 4000.0), 0.05)
        assertEquals(4.0, gainAt(dsp, 18000.0), 0.1)
    }

    @Test
    fun rewindUsesTheLatestPreampFromTheFirstFrame() {
        val dsp = ParametricEqualizerDsp()
        val output = ByteBuffer.allocateDirect(4).order(ByteOrder.nativeOrder())
        fun firstSample(): Float {
            output.clear()
            assertTrue(dsp.process(floats(floatArrayOf(1f)), output, C.ENCODING_PCM_FLOAT))
            return output.getFloat(0)
        }
        for (midRamp in listOf(false, true)) {
            dsp.configure(configuration(emptyList(), inputGain = -1.0))
            dsp.prepare(48000, 1)
            assertEquals(0.8912509f, firstSample(), 0.000001f)
            dsp.configure(configuration(emptyList(), inputGain = -24.0))
            if (midRamp) firstSample()
            dsp.reset()
            repeat(3) { assertEquals(0.06309573f, firstSample(), 0.000001f) }
        }
    }

    @Test
    fun losingTheSessionRetainsOnlyTheParametricCutUntilDisabled() {
        val dsp = ParametricEqualizerDsp()
        val filters = listOf(filter("peak", 1000.0, 8.0, 1.0))
        dsp.configure(configuration(filters, inputGain = -24.0))
        dsp.sessionFailed()
        dsp.reset()
        assertEquals(-24.0, gainAt(dsp, 1000.0), 0.01)
        dsp.configure(mapOf("enabled" to false))
        assertFalse(dsp.active)
        dsp.configure(configuration(filters, inputGain = 3.0))
        dsp.sessionFailed()
        assertFalse(dsp.active)
    }

    @Test
    fun inputGainAndSeveralFiltersAddUp() {
        val dsp = ParametricEqualizerDsp()
        dsp.configure(
            configuration(
                listOf(filter("peak", 1000.0, 6.0, 1.0), filter("peak", 1000.0, -2.0, 1.0)),
                inputGain = -3.0,
            ),
        )
        // Two peaks of one width do not sum to a third exactly off centre,
        // but at the centre their gains add.
        assertEquals(6.0 - 2.0 - 3.0, gainAt(dsp, 1000.0), 0.02)
    }

    @Test
    fun offOrUnknownEncodingLeavesTheBufferUnread() {
        val dsp = ParametricEqualizerDsp()
        dsp.prepare(48000, 2)
        val input = floats(FloatArray(8) { 0.5f })
        val output = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder())
        assertFalse(dsp.active)
        assertFalse(dsp.process(input, output, C.ENCODING_PCM_FLOAT))
        assertEquals(0, input.position())
        dsp.configure(configuration(listOf(filter("peak", 1000.0, 6.0, 1.0))))
        assertTrue(dsp.active)
        assertFalse(dsp.process(input, output, C.ENCODING_PCM_16BIT_BIG_ENDIAN))
        assertEquals(0, input.position())
        dsp.configure(mapOf("enabled" to false))
        assertFalse(dsp.active)
    }

    @Test
    fun endOfStreamKeepsTheUnwrittenPcmWhenTheCodecReusesItsMemory() {
        val dsp = ParametricEqualizerDsp()
        val write = ParametricEqualizerWrite()
        val codec = floats(floatArrayOf(0f, 0.25f, -0.5f, 0.75f, 0f))
        val input = codec.asReadOnlyBuffer().order(codec.order()).apply {
            position(4)
            limit(16)
        }
        val output = write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT)
        assertTrue(output.isDirect)
        assertNull(write.filtered)
        assertEquals(input.order(), output.order())
        assertEquals(12, output.remaining())
        assertEquals(4, input.position())
        write.forward(input, output) {
            assertEquals(0.25f, it.float, 0f)
            false
        }
        assertEquals(8, input.position())

        // AudioTrack accepted one frame. The sink still has the other two
        // when the codec reclaims the storage behind its read-only view.
        codec.putFloat(8, 1f).putFloat(12, 1f)
        assertSame(output, write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT))
        write.forward(input, output) {
            assertEquals(-0.5f, it.float, 0f)
            assertEquals(0.75f, it.float, 0f)
            true
        }
        assertEquals(input.limit(), input.position())

        // The next packet can reuse both objects with a smaller valid range.
        input.position(8)
        val next = write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT)
        assertSame(output, next)
        assertEquals(8, next.remaining())
        assertEquals(1f, next.getFloat(next.position()), 0f)
    }

    @Test
    fun flushReplacesPendingPcmWithUnmodifiedEncodedBytes() {
        val dsp = ParametricEqualizerDsp()
        dsp.prepare(48000, 1)
        dsp.configure(configuration(emptyList(), -6.0206))
        val write = ParametricEqualizerWrite()
        val codec = floats(floatArrayOf(0.5f, 0.75f))
        val input = codec.asReadOnlyBuffer().order(codec.order())
        val first = write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT)
        assertEquals(true, write.filtered)
        assertEquals(0.25f, first.getFloat(0), 1e-5f)
        write.forward(input, first) { false }
        write.clear()

        codec.putLong(0, 0x123456789abcdefL)
        val next = write.bufferFor(input, dsp, C.ENCODING_INVALID)
        assertEquals(false, write.filtered)
        codec.putLong(0, 0L)
        assertEquals(0x123456789abcdefL, next.getLong(0))
        assertEquals(0, input.position())
    }

    @Test
    fun elevenFiltersTakeEffectOnTheNextBufferWhenTheSinkNeedsARetry() {
        val dsp = ParametricEqualizerDsp()
        dsp.prepare(48000, 2)
        val write = ParametricEqualizerWrite()
        val input = floats(FloatArray(16) { 0.25f })
        val encoding = C.ENCODING_PCM_FLOAT
        val raw = write.bufferFor(input, dsp, encoding)
        assertSame(input, raw)
        raw.position(8)
        write.forward(input, raw) { false }

        dsp.configure(configuration(List(11) { filter("peak", 1000.0, 0.0, 1.0) }, -6.0206))
        assertSame(raw, write.bufferFor(input, dsp, encoding))
        assertNull(write.filtered)
        raw.position(raw.limit())
        write.forward(input, raw) { true }

        // The codec reuses the same object for the next block, with an offset.
        input.position(8)
        val processed = write.bufferFor(input, dsp, encoding)
        assertNotSame(input, processed)
        assertEquals(true, write.filtered)
        assertEquals(8, input.position())
        assertEquals(0.125f, processed.getFloat(0), 1e-5f)
        assertEquals(0.25f, input.getFloat(8), 0f)
        write.forward(input, processed) { false }
        assertEquals(8, input.position())
        assertThrows(IllegalStateException::class.java) {
            write.forward(input, processed) {
                it.position(16)
                throw IllegalStateException("Write failed")
            }
        }
        assertEquals(24, input.position())
        dsp.disable()
        assertSame(processed, write.bufferFor(input, dsp, encoding))
        // DefaultAudioSink can drop the unconsumed tail when its output stalls.
        write.forward(input, processed) { true }
        assertEquals(24, input.position())
        assertSame(input, write.bufferFor(input, dsp, encoding))
    }

    @Test
    fun flushReleasesPendingCopyAndPartialFramesPassThroughUnread() {
        val dsp = ParametricEqualizerDsp()
        dsp.configure(configuration(emptyList()))
        dsp.prepare(48000, 2)
        val write = ParametricEqualizerWrite()
        val input = floats(FloatArray(8) { 0.25f })
        assertNotSame(input, write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT))
        write.clear()
        input.limit(input.limit() - 1)
        assertSame(input, write.bufferFor(input, dsp, C.ENCODING_PCM_FLOAT))
        assertEquals(0, input.position())
    }

    @Test
    fun integerPcmKeepsItsWidthAndLevel() {
        for ((encoding, width) in listOf(
            C.ENCODING_PCM_16BIT to 2,
            C.ENCODING_PCM_24BIT to 3,
            C.ENCODING_PCM_32BIT to 4,
        )) {
            val dsp = ParametricEqualizerDsp()
            // No filter: the input gain alone, so each sample is checkable.
            dsp.configure(configuration(emptyList(), inputGain = -6.0206))
            dsp.prepare(44100, 2)
            val frames = 64
            val input = ByteBuffer.allocateDirect(frames * 2 * width).order(ByteOrder.LITTLE_ENDIAN)
            val full = 1L shl (width * 8 - 1)
            repeat(frames) { frame ->
                for (channel in 0 until 2) {
                    val sample = (if (channel == 0) full / 2 else -full / 4) + frame
                    for (byte in 0 until width) input.put((sample shr (8 * byte)).toByte())
                }
            }
            input.flip()
            val output = ByteBuffer.allocateDirect(input.remaining()).order(ByteOrder.LITTLE_ENDIAN)
            assertTrue(dsp.process(input, output, encoding))
            assertFalse(input.hasRemaining())
            output.flip()
            assertEquals(frames * 2 * width, output.remaining())
            repeat(frames) { frame ->
                for (channel in 0 until 2) {
                    var sample = 0L
                    for (byte in 0 until width) {
                        val value = output.get().toLong()
                        sample = sample or ((if (byte == width - 1) value else value and 0xFF) shl (8 * byte))
                    }
                    val want = ((if (channel == 0) full / 2 else -full / 4) + frame) / 2.0
                    // Half the level, within the dither of 16-bit output and
                    // the rounding of the gain written in dB.
                    val slack = (if (width == 2) 1.6 else 1.0) + abs(want) * 1e-6
                    assertTrue("$encoding $frame $channel", abs(sample - want) <= slack)
                }
            }
        }
    }

    @Test
    fun changingAFilterSlidesWithoutAJump() {
        val dsp = ParametricEqualizerDsp()
        dsp.configure(configuration(listOf(filter("peak", 1000.0, 0.5, 1.0))))
        dsp.prepare(48000, 1)
        val constant = FloatArray(4800) { 0.25f }
        val first = ByteBuffer.allocateDirect(constant.size * 4).order(ByteOrder.nativeOrder())
        assertTrue(dsp.process(floats(constant), first, C.ENCODING_PCM_FLOAT))
        dsp.configure(configuration(listOf(filter("peak", 1000.0, 12.0, 1.0)), inputGain = -12.0))
        val second = ByteBuffer.allocateDirect(constant.size * 4).order(ByteOrder.nativeOrder())
        assertTrue(dsp.process(floats(constant), second, C.ENCODING_PCM_FLOAT))
        second.flip()
        var previous = first.getFloat((constant.size - 1) * 4)
        var largest = 0f
        for (index in constant.indices) {
            val value = second.getFloat(index * 4)
            largest = maxOf(largest, abs(value - previous))
            previous = value
        }
        // The input gain falls by 12 dB over 5 ms (240 frames), not at once.
        assertTrue("step $largest", largest < 0.01f)
        assertEquals(0.25f * 0.2512f, previous, 0.002f)
    }
}
