package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UsbOutputEventsTest {
    private fun name(product: String?) = UsbOutputEvents.outputName(product, "Example Phone")

    @Test
    fun `an output keeps the name its maker gave it`() {
        assertEquals("Example DAC", name("Example DAC"))
        assertEquals("Example DAC", name("USB-Audio - Example DAC"))
        assertEquals("Example DAC", name(" Example DAC "))
    }

    @Test
    fun `an output without a name of its own has none`() {
        assertNull(name(null))
        assertNull(name("  "))
        assertNull(name("USB-Audio - "))
        assertNull(name("example phone"))
    }
}
