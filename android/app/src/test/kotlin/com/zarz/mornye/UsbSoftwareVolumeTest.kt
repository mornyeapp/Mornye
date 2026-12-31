package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class UsbSoftwareVolumeTest {
    @Test
    fun startsOffAndEnablingStartsQuietEvenWhenTheDacHasItsOwnVolume() {
        val writes = mutableListOf<Double>()
        var saved: Int? = null
        val profile = UsbSoftwareVolume.restore(null, true) { saved = it }
        assertFalse(profile.enabled)
        assertNull(profile.db)
        profile.select(true, true, writes::add)
        profile.select(true, true, writes::add)
        assertEquals(listOf(-48.0), writes)
        assertEquals(-48.0, profile.db)
        profile.change(-47.4, writes::add)
        profile.change(-47.6, writes::add)
        assertEquals(listOf(-48.0, -47.5), writes)
        assertEquals(-47.5, UsbSoftwareVolume.restore(saved, true) {}.db)
        profile.change(5.0, writes::add)
        assertEquals(0.0, profile.db)
        profile.change(-150.0, writes::add)
        assertEquals(-96.0, profile.db)
        assertThrows(IllegalStateException::class.java) { profile.change(Double.NaN, writes::add) }
    }

    @Test
    fun aFailedWriteOrAccidentalDisableCannotDropTheCutWhilePlaying() {
        var saved: Int? = 90
        val profile = UsbSoftwareVolume.restore(saved, true) { saved = it }
        val writes = mutableListOf<Double>()
        val error = assertThrows(IllegalStateException::class.java) { profile.select(false, true, writes::add) }
        assertEquals("pause_required", error.message)
        assertTrue(writes.isEmpty())
        assertThrows(IllegalStateException::class.java) { profile.change(-3.0) { error("lost") } }
        assertThrows(IllegalStateException::class.java) { profile.select(false, false) { error("lost") } }
        assertEquals(90, saved)
        assertEquals(-51.0, profile.db)
        profile.select(false, false) { assertEquals(0.0, it, 0.0) }
        assertFalse(profile.enabled)
        assertNull(saved)
        assertThrows(IllegalStateException::class.java) { profile.change(0.0) {} }
    }

    @Test
    fun savedAndLiveLevelsUseTheSameRangeButOnlyPlaybackGetsAToken() {
        var saved: Int? = null
        val profile = UsbSoftwareVolume.restore(null, true) { saved = it }
        assertThrows(IllegalStateException::class.java) { profile.control(1) }
        profile.select(true, false) {}
        profile.change(-71.2) {}
        val idle = profile.control(1)
        assertEquals(-71.0, idle["currentDb"])
        assertEquals(0.5, idle["stepDb"])
        assertEquals(true, idle["software"])
        assertEquals(false, idle["blocked"])
        assertEquals(true, idle["available"])
        assertFalse(idle.containsKey("token"))
        val connected = UsbSoftwareVolume.restore(saved, true) {}
        assertEquals(idle + ("token" to 120), connected.control(1, 120))
    }

    @Test
    fun profilesFollowTheDacAndNeverRestoreALoudLevelToAnUnidentifiedDongle() {
        val first = UsbSoftwareVolume.key(8, 12, "first")
        assertEquals(first, UsbSoftwareVolume.key(8, 12, "first"))
        assertFalse("first" in first)
        assertTrue(first != UsbSoftwareVolume.key(8, 12, "second"))
        assertTrue(first != UsbSoftwareVolume.key(8, 13, "first"))
        assertTrue(first != UsbSoftwareVolume.key(8, 12, null))
        assertTrue(UsbSoftwareVolume.mayApply(setOf(first), 8, 12))
        assertFalse(UsbSoftwareVolume.mayApply(setOf(first), 8, 1))
        assertFalse(UsbSoftwareVolume.mayApply(setOf(first), 9, 12))
        assertFalse(UsbSoftwareVolume.mayApply(emptySet(), 8, 12))
        assertEquals(-5.0, UsbSoftwareVolume.restore(182, true) {}.db)
        assertEquals(-48.0, UsbSoftwareVolume.restore(182, false) {}.db)
        assertEquals(-90.0, UsbSoftwareVolume.restore(12, false) {}.db)
        assertEquals(-96.0, UsbSoftwareVolume.restore(9999, true) {}.db)
    }
}
