package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PlayerWidgetSizeTest {
    @Test
    fun aFourByTwoWidgetKeepsItsWideRowOnAFourColumnLauncher() {
        assertEquals(PlayerWidgetSize.WIDE, playerWidgetSize(373, 204))
        assertEquals(PlayerWidgetSize.WIDE, playerWidgetSize(340, 150))
    }

    @Test
    fun sizesTooNarrowForTheWideRowStillGetAllThreeControls() {
        // Four cells of a five column launcher, then three cells of four.
        assertEquals(PlayerWidgetSize.NARROW, playerWidgetSize(300, 150))
        assertEquals(PlayerWidgetSize.NARROW, playerWidgetSize(280, 204))
        assertEquals(PlayerWidgetSize.NARROW, playerWidgetSize(230, 150))
        // Two by two, and a narrow column of three rows.
        assertEquals(PlayerWidgetSize.COVER, playerWidgetSize(180, 204))
        assertEquals(PlayerWidgetSize.COVER, playerWidgetSize(160, 150))
        assertEquals(PlayerWidgetSize.COVER, playerWidgetSize(180, 320))
    }

    @Test
    fun onlyTheNarrowestSizeKeepsThePlayButtonAlone() {
        assertEquals(PlayerWidgetSize.MINI, playerWidgetSize(159, 150))
        assertEquals(PlayerWidgetSize.MINI, playerWidgetSize(140, 320))
    }

    @Test
    fun tallSizesLeadWithTheCover() {
        assertEquals(PlayerWidgetSize.TALL, playerWidgetSize(200, 240))
        assertEquals(PlayerWidgetSize.TALL, playerWidgetSize(373, 420))
    }

    @Test
    fun transparencyFadesTheBackgroundAndBringsInTheEdge() {
        assertEquals(255, playerWidgetBackgroundAlpha(0))
        assertEquals(127, playerWidgetBackgroundAlpha(50))
        assertEquals(0, playerWidgetBackgroundAlpha(100))
        // A stored value outside the range does not break the widget.
        assertEquals(0, playerWidgetBackgroundAlpha(140))
        assertEquals(255, playerWidgetBackgroundAlpha(-5))
        assertEquals(0, playerWidgetRimAlpha(0))
        assertTrue(playerWidgetRimAlpha(5) in 1..51)
        assertEquals(playerWidgetRimAlpha(30), playerWidgetRimAlpha(100))
    }
}
