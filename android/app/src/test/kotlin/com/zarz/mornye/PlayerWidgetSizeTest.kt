package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
        assertEquals(PlayerWidgetSize.TALL, playerWidgetSize(373, 320))
        assertEquals(PlayerWidgetSize.TALL, playerWidgetSize(220, 420))
    }

    @Test
    fun fourByFourIsTheImmersiveSize() {
        assertEquals(PlayerWidgetSize.IMMERSIVE, playerWidgetSize(373, 420))
        assertEquals(PlayerWidgetSize.IMMERSIVE, playerWidgetSize(250, 330))
    }

    @Test
    fun aSingleColumnIsASquareCoverAtAnyHeight() {
        assertEquals(PlayerWidgetSize.TINY, playerWidgetSize(93, 102))
        // One column four rows high, the shape the old layouts stretched into.
        assertEquals(PlayerWidgetSize.TINY, playerWidgetSize(93, 420))
        assertEquals(PlayerWidgetSize.TINY, playerWidgetSize(129, 129))
    }

    @Test
    fun aSingleRowIsAStripOrTheCoverWithPlay() {
        // Two cells of one row keep the filled cover with title and play.
        assertEquals(PlayerWidgetSize.MINI, playerWidgetSize(180, 102))
        assertEquals(PlayerWidgetSize.STRIP, playerWidgetSize(275, 102))
        assertEquals(PlayerWidgetSize.STRIP, playerWidgetSize(470, 110))
    }

    @Test
    fun onlyLayoutsWithRoomShowTheProgressLine() {
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.IMMERSIVE, 420))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.STRIP, 102))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.WIDE, 148))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.WIDE, 140))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.COVER, 204))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.TINY, 102))
    }

    @Test
    fun theProgressLineMovesOnFromTheLastPosition() {
        // Playing: 10 s read at 1000, two seconds later, at normal speed.
        assertEquals(12_000L, playerWidgetPosition(10_000, 1_000, 1.0, 180_000, 3_000))
        assertEquals(13_000L, playerWidgetPosition(10_000, 1_000, 1.5, 180_000, 3_000))
        // Paused, or a clock behind the reading: it stays put.
        assertEquals(10_000L, playerWidgetPosition(10_000, 1_000, 0.0, 180_000, 9_000))
        assertEquals(10_000L, playerWidgetPosition(10_000, 5_000, 1.0, 180_000, 3_000))
        // Never past the end of the song.
        assertEquals(180_000L, playerWidgetPosition(179_000, 0, 1.0, 180_000, 60_000))
    }

    @Test
    fun timesReadAsMinutesThenHours() {
        assertEquals("0:00", playerWidgetClock(0))
        assertEquals("3:07", playerWidgetClock(187_400))
        assertEquals("1:02:09", playerWidgetClock(3_729_000))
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
