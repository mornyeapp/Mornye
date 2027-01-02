package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveUpdateTest {
    @Test
    fun oppoUsesSystemProgressForEitherDeviceIdentifier() {
        assertFalse(supportsRunViews("OPPO", "other"))
        assertFalse(supportsRunViews("other", "Oppo"))
        assertFalse(supportsRunViews("OnePlus", "other"))
        assertFalse(supportsRunViews("other", "oneplus"))
        assertFalse(supportsRunViews("realme", "other"))
        assertTrue(supportsRunViews("Google", "google"))
        assertTrue(supportsRunViews("other", "other"))
    }

    @Test
    fun `only a download that moves on is live`() {
        for (status in listOf("preparing", "downloading", "finalizing")) {
            assertTrue(status, isLiveDownloadStatus(status))
        }
        for (status in listOf("waiting_wifi", "rate_limited", "verification_required", "")) {
            assertFalse(status, isLiveDownloadStatus(status))
        }
    }

    @Test
    fun `work that can start by itself is not live`() {
        assertTrue(isLiveWorkKind("batch_1"))
        assertTrue(isLiveWorkKind("app_update"))
        assertFalse(isLiveWorkKind("library_scan"))
        assertTrue(isLiveWorkKind("link_transfer_in_1"))
        assertFalse(isLiveWorkKind("network_edit_1"))
    }

    @Test
    fun `the chip counts songs while the count fits`() {
        assertEquals("78%", liveChipText(RunProgress(0, 1, 78)))
        assertNull(liveChipText(RunProgress(0, 1, -1)))
        assertEquals("13/25", liveChipText(RunProgress(12, 25, 49)))
        assertEquals("999/999", liveChipText(RunProgress(999, 999, 99)))
        assertEquals("49%", liveChipText(RunProgress(490, 1000, 49)))
    }

    @Test
    fun `the chip says what the person chose`() {
        val run = RunProgress(3, 9, 40)
        assertEquals("4/9", liveChipText(run, OutsideLook.COUNT_SONGS))
        assertEquals("40%", liveChipText(run, OutsideLook.COUNT_PERCENT))
        assertNull(liveChipText(run, OutsideLook.COUNT_OFF))
    }

    @Test
    fun `a song goes on from where it is now`() {
        assertEquals(15_000, handoffPosition(10_000, 5_000, 1.0, 60_000))
        assertEquals(10_000, handoffPosition(10_000, 5_000, 0.0, 60_000))
        assertEquals(60_000, handoffPosition(55_000, 10_000, 1.0, 60_000))
        assertEquals(10_000, handoffPosition(10_000, -500, 1.0, 0))
    }
}
