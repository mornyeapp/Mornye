package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OutsideTest {
    private fun song(index: Int, state: RunSongState, cover: String = "cover$index", album: String = "") =
        RunSong("Song $index", "Artist", cover, state, album)

    private fun run(done: Int, waiting: Int) = List(done) { song(it, RunSongState.DONE) } +
        song(done, RunSongState.NOW) + List(waiting) { song(done + 1 + it, RunSongState.WAITING) }

    @Test
    fun `a short run is kept whole and a long one around its song`() {
        assertEquals(9, RunSongs.around(run(done = 4, waiting = 4)).songs.size)
        val long = RunSongs.around(run(done = 200, waiting = 800))
        assertEquals("Song 200", long.now?.title)
        assertEquals("Song 199", long.done.first().title)
        assertEquals("Song 201", long.waiting.first().title)
        assertTrue(long.songs.size <= 18)
    }

    @Test
    fun `songs survive being stored`() {
        val songs = RunSongs(run(done = 1, waiting = 1) + song(9, RunSongState.FAILED))
        assertEquals(songs, RunSongs.parse(songs.toJson()))
        assertEquals(RunSongs(), RunSongs.parse("not json"))
        assertEquals(RunSongs(), RunSongs.parse(null))
    }

    @Test
    fun `an album is only one when all songs share it`() {
        val album = List(3) { song(it, RunSongState.WAITING, cover = "same", album = "Album") }
        assertNotNull(RunSongs(album).album)
        assertNull(RunSongs(album.take(1)).album)
        assertNull(RunSongs(album + song(4, RunSongState.WAITING)).album)
    }

    @Test
    fun `the time left waits until it can be guessed`() {
        val clock = RunClock()
        assertNull(clock.left(0f, 0))
        assertNull(clock.left(0.01f, 3_000))
        assertEquals(30_000L, clock.left(0.25f, 10_000))
        // The same guess stands for a second.
        assertEquals(30_000L, clock.left(0.30f, 10_500))
        // Fewer done than before is another run.
        assertNull(clock.left(0.05f, 12_000))
    }

    @Test
    fun `a newer version is recognised as in the app`() {
        for ((latest, current, newer) in listOf(
            Triple("5.6.2", "5.6.1", true), Triple("5.10.0", "5.9.9", true), Triple("5.6.1", "5.6.1", false),
            Triple("5.6.0", "5.6.1", false), Triple("5.6.1", "5.6.1-preview2", true), Triple("5.6.1-preview2", "5.6.1", false),
            Triple("5.6.1-preview10", "5.6.1-preview2", true), Triple("nightly", "5.6.1", false),
        )) {
            assertEquals("$latest after $current", newer, VersionNotice.isNewer(latest, current))
        }
    }

    @Test
    fun `the channel decides which release counts`() {
        val body = """[{"tag_name":"v6.0.0-beta1","prerelease":true,"body":""},{"tag_name":"v5.7.0","body":"- One"}]"""
        assertEquals("6.0.0-beta1", VersionNotice.newest(body, "preview")?.version)
        assertEquals("5.7.0", VersionNotice.newest(body, "stable")?.version)
        assertNull(VersionNotice.newest("[]", "stable"))
    }

    @Test
    fun `the notice takes the first three points without their marks`() {
        val notes = """
            ## Added
            - **Queue** in [the player](https://example.com). Swipe up to open it.
            * `Second` point.
            Words that are no point.
            - **A new heading**: What it means, at length.
            - Fourth
        """.trimIndent()
        assertEquals(listOf("Queue in the player", "Second point", "A new heading"), VersionNotice.highlights(notes))
        assertEquals(listOf("A heading"), VersionNotice.highlights("- **A heading:** More of it."))
    }

    @Test
    fun `an old choice of the default layout follows the default`() {
        assertEquals(PLAYER_WIDGET_COVERS, playerWidgetLook(null))
        assertEquals(PLAYER_WIDGET_COVERS, playerWidgetLook("detailed"))
        assertEquals(PLAYER_WIDGET_DETAILED, playerWidgetLook(PLAYER_WIDGET_DETAILED))
        assertEquals(PLAYER_WIDGET_CLASSIC, playerWidgetLook(PLAYER_WIDGET_CLASSIC))
    }

    @Test
    fun `everything in the covers layout stays inside the widget`() {
        for (width in 40..900 step 10) for (height in 40..900 step 10) for (next in 0..4) {
            val plan = CoversPlan(width.toFloat(), height.toFloat(), next, artist = true)
            val name = "$width x $height with $next, ${plan.form}"
            val places = plan.buttons.map { it.second } + plan.play + listOfNotNull(plan.line, plan.times)
            for (place in places) {
                assertTrue("$name: $place", place.left >= 0 && place.top >= -0.5f)
                assertTrue("$name: $place", place.right <= width + 0.5f && place.bottom <= height + 0.5f)
            }
            for ((command, place) in plan.buttons) {
                // Only a row lower than the buttons makes them smaller.
                assertTrue("$name: $command is ${place.width} wide", place.width >= minOf(36, height - 12))
                assertFalse("$name: $command under Play", place.right > plan.play.left && place.y in plan.play.top..plan.play.bottom &&
                    place.left < plan.play.right)
            }
            assertTrue("$name: words", plan.form == CoversPlan.Form.CELL || plan.text.width >= 50)
            assertTrue("$name: rows", plan.rows <= next && plan.pieces <= next)
        }
    }

    @Test
    fun `every row of the covers layout has previous, play and next beside its words`() {
        for (width in PLAYER_WIDGET_ROW_WIDTH..900) for (height in 40..129) {
            val plan = CoversPlan(width.toFloat(), height.toFloat(), next = 4, artist = true)
            val name = "$width x $height"
            assertEquals(name, CoversPlan.Form.ROW, plan.form)
            val places = plan.buttons.toMap()
            assertEquals(name, setOf("previous", "next"), places.keys)
            val previous = places.getValue("previous")
            val next = places.getValue("next")
            assertTrue("$name: order", previous.right <= next.left)
            // Words end before the buttons begin, beside them or above them.
            val lines = if (plan.artist) (plan.titleSize + plan.artistSize) * 1.18f + 3 else plan.titleSize * 1.18f
            val bottom = plan.text.top + lines
            assertTrue("$name: words on the cover", plan.text.left >= plan.picture.right)
            assertTrue("$name: words from ${plan.text.top}", plan.text.top >= 0 && bottom <= height)
            for (place in listOf(previous, next, plan.play)) {
                assertTrue("$name: words on $place", plan.text.right <= place.left || bottom <= place.top)
                assertTrue("$name: cover on $place", plan.picture.right <= place.left)
            }
        }
        // Four columns of a phone name the artist too.
        assertTrue(CoversPlan(372f, 96f, next = 4, artist = true).artist)
    }

    /** A phone set to small text gives a widget 526 by 877 dp, which is no tablet's. */
    @Test
    fun `a widget taller than wide stacks the covers layout`() {
        for (width in 300..900 step 10) for (height in 290..1200 step 10) {
            val plan = CoversPlan(width.toFloat(), height.toFloat(), next = 4, artist = true)
            val name = "$width x $height, ${plan.form}"
            if (height >= width) {
                assertEquals(name, CoversPlan.Form.TALL, plan.form)
                assertTrue("$name: cover ${plan.picture.height}", plan.picture.height >= width * 0.38f)
            }
            if (plan.form == CoversPlan.Form.TALL) continue
            // Beside the cover the list follows the buttons without a hole.
            val list = plan.rowsArea.bottom - plan.rows * CoversPlan.ROW_HEIGHT
            assertTrue("$name: hole", plan.rows == 0 || list - plan.play.bottom <= 90)
            assertTrue("$name: list on the buttons", plan.rows == 0 || list >= plan.play.bottom)
        }
        assertEquals(4, CoversPlan(526f, 877f, next = 4, artist = true).rows)
    }

    /** Only the cover may follow a room that is not the size the launcher told. */
    @Test
    fun `what must not be stretched lies on the stage of the covers layout`() {
        for (width in 40..900 step 10) for (height in 40..900 step 10) for (next in 0..4) {
            val plan = CoversPlan(width.toFloat(), height.toFloat(), next, artist = true)
            val name = "$width x $height with $next, ${plan.form}"
            val stage = plan.stage
            val line = plan.line.takeIf { plan.form != CoversPlan.Form.ROW }
            for (place in plan.buttons.map { it.second } + plan.play + listOfNotNull(line, plan.times)) {
                assertTrue("$name: $place", place.top >= stage.top - 0.5f && place.bottom <= stage.bottom + 0.5f)
            }
            assertTrue("$name: words", plan.text.top >= stage.top)
            if (plan.form == CoversPlan.Form.TALL) assertEquals(name, plan.picture.bottom, stage.top)
            // The wave reaches half its stroke and its height beyond its middle.
            val times = plan.times ?: continue
            assertTrue("$name: times", times.top >= line!!.y + 5.2f)
        }
    }
}
