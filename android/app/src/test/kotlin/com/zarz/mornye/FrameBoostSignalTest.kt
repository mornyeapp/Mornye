package com.zarz.mornye

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FrameBoostSignalTest {
    @Test
    fun asksOnlyWhileTheAppShows() {
        assertTrue(frameBoostAllowed(sdk = 36, shown = true, powerSave = false))
        assertFalse(frameBoostAllowed(sdk = 36, shown = false, powerSave = false))
    }

    @Test
    fun batterySaverKeepsItOff() {
        assertFalse(frameBoostAllowed(sdk = 36, shown = true, powerSave = true))
    }

    @Test
    fun olderAndroidIsLeftAlone() {
        assertFalse(frameBoostAllowed(sdk = 32, shown = true, powerSave = false))
        assertTrue(frameBoostAllowed(sdk = 33, shown = true, powerSave = false))
    }
}
