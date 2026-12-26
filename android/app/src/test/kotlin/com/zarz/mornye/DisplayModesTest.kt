package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DisplayModesTest {
    private val outer60 = DisplayModeOption(1, 1080, 2520, 60f)
    private val outer120 = DisplayModeOption(2, 1080, 2520, 120f)
    private val inner60 = DisplayModeOption(3, 1840, 2208, 60f)
    private val inner120 = DisplayModeOption(4, 1840, 2208, 120f)

    @Test
    fun picksTheFastestModeWithoutChangingTheResolution() {
        val full60 = DisplayModeOption(5, 1440, 3360, 60f)
        val reduced144 = DisplayModeOption(6, 1080, 2520, 144f)
        assertEquals(full60, fastestMode(full60, listOf(outer60, outer120, full60, reduced144)))
        assertEquals(reduced144, fastestMode(outer60, listOf(outer60, outer120, full60, reduced144)))
    }

    @Test
    fun theModeItAskedForLeadsToTheSameChoice() {
        val modes = listOf(outer60, outer120)
        assertEquals(outer120, fastestMode(outer60, modes))
        assertEquals(outer120, fastestMode(outer120, modes))
    }

    @Test
    fun unfoldingLeadsToAModeOfTheOtherScreen() {
        assertEquals(outer120, fastestMode(outer60, listOf(outer60, outer120)))
        assertEquals(inner120, fastestMode(inner60, listOf(inner60, inner120)))
    }

    @Test
    fun aDisplayWithoutAMatchingModeGetsNoRequest() {
        assertNull(fastestMode(outer60, emptyList()))
        assertNull(fastestMode(outer60, listOf(inner60, inner120)))
    }
}
