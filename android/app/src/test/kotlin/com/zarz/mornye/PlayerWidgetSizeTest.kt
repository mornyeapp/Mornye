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
        assertEquals(PlayerWidgetSize.MINI, playerWidgetSize(229, 102))
        assertEquals(PlayerWidgetSize.STRIP, playerWidgetSize(372, 102))
        assertEquals(PlayerWidgetSize.STRIP, playerWidgetSize(470, 110))
        // Four cells of a five column launcher put the buttons below the title, or beside it in a low row.
        assertEquals(PlayerWidgetSize.STRIP_STACKED, playerWidgetSize(276, 102))
        assertEquals(PlayerWidgetSize.STRIP_STACKED, playerWidgetSize(230, 80))
        assertEquals(PlayerWidgetSize.STRIP_LOW, playerWidgetSize(276, 56))
        assertEquals(PlayerWidgetSize.STRIP, playerWidgetSize(553, 51))
    }

    @Test
    fun onlyLayoutsWithRoomShowTheProgressLine() {
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.IMMERSIVE, 420))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.STRIP, 102))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.STRIP, 51))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.STRIP_STACKED, 102))
        assertTrue(playerWidgetShowsProgress(PlayerWidgetSize.WIDE, 148))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.WIDE, 140))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.COVER, 204))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.TINY, 102))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.STRIP, 40))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.STRIP_STACKED, 84))
        assertFalse(playerWidgetShowsProgress(PlayerWidgetSize.STRIP_LOW, 56))
    }

    @Test
    fun aRowTooLowForTwoLinesKeepsTheTitleAlone() {
        fun shown(look: String, width: Int, height: Int) =
            playerWidgetShowsArtist(playerWidgetLayoutSize(look, width, height), width, height)
        for ((width, height) in listOf(372 to 102, 276 to 120, 372 to 204, 180 to 60)) {
            assertTrue("detailed at $width x $height", shown(PLAYER_WIDGET_DETAILED, width, height))
            assertTrue("classic at $width x $height", shown(PLAYER_WIDGET_CLASSIC, width, height))
        }
        for ((width, height) in listOf(553 to 51, 276 to 56)) {
            assertFalse("detailed at $width x $height", shown(PLAYER_WIDGET_DETAILED, width, height))
            assertFalse("classic at $width x $height", shown(PLAYER_WIDGET_CLASSIC, width, height))
        }
        // The detailed row puts its line and its buttons there instead.
        assertFalse(shown(PLAYER_WIDGET_DETAILED, 276, 102))
        assertTrue(shown(PLAYER_WIDGET_CLASSIC, 276, 102))
    }

    @Test
    fun theClassicLookPicksItsThreeLayoutsAsBeforeAtTheSizesItAllowed() {
        // 4x2 on a four column launcher keeps the wide row; on five columns
        // and at 2x2 it was the filled cover with play.
        assertEquals(PlayerWidgetSize.CLASSIC_WIDE, playerWidgetClassicSize(373, 204))
        assertEquals(PlayerWidgetSize.CLASSIC_WIDE, playerWidgetClassicSize(340, 120))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(300, 160))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(180, 204))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(120, 120))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(199, 320))
        assertEquals(PlayerWidgetSize.CLASSIC_TALL, playerWidgetClassicSize(200, 240))
        assertEquals(PlayerWidgetSize.CLASSIC_TALL, playerWidgetClassicSize(373, 420))
    }

    @Test
    fun theClassicLookGivesSizesSmallerThanItAllowedTheFilledCover() {
        // One cell, one column four rows high, and one row at any width.
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(93, 102))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(93, 420))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(373, 102))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(470, 40))
        assertEquals(PlayerWidgetSize.CLASSIC_COMPACT, playerWidgetClassicSize(40, 40))
    }

    @Test
    fun theClassicPlayButtonKeepsItsRoomAtTheSmallestSizes() {
        assertEquals(12, playerWidgetClassicPadding(120, 120))
        assertEquals(12, playerWidgetClassicPadding(373, 76))
        assertEquals(10, playerWidgetClassicPadding(373, 72))
        assertEquals(0, playerWidgetClassicPadding(52, 300))
        assertEquals(0, playerWidgetClassicPadding(40, 40))
        // A low row shrinks the button first.
        assertEquals(6, playerWidgetClassicPadding(553, 51, play = 39))
    }

    @Test
    fun aWidgetKeepsTodaysLayoutsUnlessItChoseTheClassicLook() {
        val sizes = listOf(
            40 to 40, 93 to 102, 93 to 420, 180 to 102, 373 to 102, 180 to 204,
            300 to 160, 373 to 204, 220 to 350, 373 to 420,
        )
        for ((width, height) in sizes) {
            val today = playerWidgetSize(width, height)
            assertEquals(today, playerWidgetLayoutSize(null, width, height))
            assertEquals(today, playerWidgetLayoutSize("detailed", width, height))
            assertEquals(today, playerWidgetLayoutSize("unknown", width, height))
            assertFalse(today.name.startsWith("CLASSIC"))
            val classic = playerWidgetLayoutSize(PLAYER_WIDGET_CLASSIC, width, height)
            assertEquals(playerWidgetClassicSize(width, height), classic)
            // The classic look has no progress line at any size.
            assertFalse(playerWidgetShowsProgress(classic, height))
        }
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
    fun theSheetDrawsAWidgetAtItsOwnSizeAndShrinksOnlyOneThatDoesNotFit() {
        // Two by one and four by two fit a 364 dp sheet as they are.
        assertEquals(1f, playerWidgetPreviewScale(180, 70, 364, 220), 0f)
        assertEquals(1f, playerWidgetPreviewScale(364, 148, 364, 220), 0f)
        // Four by four is too tall, a tablet's wide row too wide.
        assertEquals(0.5f, playerWidgetPreviewScale(360, 440, 364, 220), 0f)
        assertEquals(0.5f, playerWidgetPreviewScale(728, 150, 364, 220), 0f)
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
