package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OutputTuningTest {
    @Test
    fun `nothing set by hand leaves every value to the app`() {
        for (tuning in listOf(OutputTuning(null), OutputTuning(emptyMap<String, Any>()))) {
            assertEquals(0, tuning.usbBits)
            assertEquals(0, tuning.usbBufferMs)
            assertEquals(0, tuning.usbQueueMs)
            assertEquals(0, tuning.usbTransferMs)
            assertFalse(tuning.gentleFilter)
            assertFalse(tuning.shared)
            assertEquals(12, tuning.performance)
            assertEquals(0, tuning.format)
            assertEquals(0, tuning.bursts)
        }
    }

    @Test
    fun `an exclusive stream is always low latency`() {
        assertEquals(12, OutputTuning(mapOf("aaudioPerformance" to "powerSaving")).performance)
        val shared = mapOf("aaudioSharing" to "shared")
        assertTrue(OutputTuning(shared).shared)
        assertEquals(12, OutputTuning(shared).performance)
        assertEquals(10, OutputTuning(shared + ("aaudioPerformance" to "none")).performance)
        assertEquals(11, OutputTuning(shared + ("aaudioPerformance" to "powerSaving")).performance)
    }

    @Test
    fun `each sample format has its own Oboe number`() {
        val numbers = listOf("auto", "pcm16", "float32", "pcm24", "pcm32", "unknown")
            .map { OutputTuning(mapOf("aaudioFormat" to it)).format }
        assertEquals(listOf(0, 1, 2, 3, 4, 0), numbers)
    }

    @Test
    fun `a value that makes no sense counts as none`() {
        assertEquals(0, OutputTuning(mapOf("usbBufferMs" to -5)).usbBufferMs)
        assertEquals(0, OutputTuning(mapOf("usbBufferMs" to "long")).usbBufferMs)
        assertEquals(500, OutputTuning(mapOf("usbBufferMs" to 500L)).usbBufferMs)
    }
}
