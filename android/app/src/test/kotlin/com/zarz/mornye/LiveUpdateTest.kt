package com.zarz.mornye

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveUpdateTest {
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
        assertFalse(isLiveWorkKind("link_transfer_1"))
    }
}
