package com.zarz.mornye

import com.zarz.mornye.MornyePlan.Form
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MornyePlanTest {
    private fun plan(width: Int, height: Int, list: Int = 4, recent: Int = 7) =
        MornyePlan(width.toFloat(), height.toFloat(), list, recent)

    @Test
    fun `each room gets the arrangement drawn for it`() {
        for ((room, form) in listOf(
            (81 to 84) to Form.CELL, (178 to 84) to Form.HALF, (372 to 84) to Form.ROW, (600 to 104) to Form.ROW,
            (178 to 188) to Form.COLUMN, (268 to 246) to Form.COLUMN, (372 to 188) to Form.BESIDE,
            (560 to 188) to Form.WIDE, (600 to 330) to Form.LARGE, (372 to 274) to Form.STACK, (372 to 400) to Form.STACK,
            (372 to 690) to Form.LIST,
            // Phones set to small text, as wide in dp as a tablet.
            (592 to 877) to Form.LIST, (526 to 476) to Form.STACK,
        )) {
            assertEquals("$room", form, plan(room.first, room.second).form)
        }
    }

    @Test
    fun `without songs that follow there is no band and the cover is larger`() {
        for ((width, height) in listOf(372 to 400, 560 to 188, 600 to 330, 372 to 274, 372 to 690)) {
            val name = "$width x $height"
            val alone = plan(width, height, list = 0, recent = 1)
            assertNull(name, alone.band)
            assertTrue(name, alone.rows.isEmpty())
            assertTrue(name, alone.cover.width >= plan(width, height, recent = 1).cover.width)
        }
    }

    @Test
    fun `the tallest one is a list only with three entries for it`() {
        assertEquals(7, plan(372, 690).rows.size + 1)
        assertEquals(Form.LIST, plan(372, 690, recent = 3).form)
        val few = plan(372, 690, recent = 2)
        assertEquals(Form.COLUMN, few.form)
        assertEquals(4, few.rows.size)
    }

    /** Every place a word or a picture gets, with what may touch it and what may not. */
    @Test
    fun `nothing leaves the widget or lies on something else`() {
        for (width in 40..900 step 10) for (height in 40..900 step 10) for (list in 0..4) for (kind in 0..5) {
            val plan = MornyePlan(
                width.toFloat(), height.toFloat(), list, recent = if (kind < 3) list + 2 else 0,
                artist = kind % 3 != 1, bar = kind == 4, bare = kind == 4, action = kind != 5,
            )
            val name = "$width x $height with $list, $kind, ${plan.form}"
            val drawn = listOfNotNull(plan.cover, plan.sign, plan.progress, plan.play) +
                plan.rows.flatMap { listOf(it.cover, it.play, it.touch) }
            for (place in drawn) {
                assertTrue("$name: $place", place.left >= -0.1f && place.top >= -0.1f)
                assertTrue("$name: $place", place.right <= width + 0.1f && place.bottom <= height + 0.1f)
                assertTrue("$name: $place", place.width > 0 && place.height > 0)
            }
            val lines = listOfNotNull(plan.label, plan.title, plan.text) + plan.rows.flatMap { listOf(it.title, it.artist) }
            for (line in lines) {
                assertTrue("$name: $line", line.width >= 36 && line.right <= width)
                assertTrue("$name: $line", line.base - line.size * 0.72f >= 0 && line.base <= height)
            }
            val sign = plan.sign
            if (sign != null) {
                assertFalse("$name: the sign on the cover", plan.cover.right > sign.left && plan.cover.top < sign.bottom)
                val title = plan.title!!
                assertFalse("$name: the title under the sign", title.right > sign.left && title.base - title.size * 0.72f < sign.bottom)
            }
            val order = listOfNotNull(plan.label, plan.title, plan.text).map { it.base }
            assertEquals(name, order.sorted(), order)
            assertTrue("$name: rows", plan.rows.size <= maxOf(list, if (plan.form == Form.LIST) list + 1 else 0))
            for ((first, second) in plan.rows.zipWithNext()) {
                assertTrue("$name: a cover on the next", second.cover.top >= first.cover.bottom)
                assertTrue("$name: a touch area on the next", second.touch.top >= first.touch.bottom - 0.1f)
            }
            val band = plan.band ?: continue
            for (row in plan.rows) assertTrue("$name: a row outside the band", row.cover.top >= band.top && row.cover.left > band.left)
            val play = plan.play
            if (band.top > 0 && play != null) assertTrue("$name: the button on the band", play.bottom <= band.top)
            if (band.left > 0) assertTrue("$name: words on the band", plan.title!!.right <= band.left)
        }
    }

    @Test
    fun `buttons take touches from 48 dp where there is room`() {
        val plan = plan(372, 400)
        for (row in plan.rows) {
            assertEquals(48f, row.touch.width, 0.1f)
            assertEquals(48f, row.touch.height, 0.1f)
        }
        val capsule = plan.touch(plan.play!!.copy(right = plan.play!!.left + 80))
        assertEquals(48f, capsule.height, 0.1f)
        assertTrue(plan.rows.first().touch.top >= capsule.bottom)
    }

    @Test
    fun `languages from right to left see it mirrored`() {
        val plan = plan(560, 188)
        val turned = MornyePlan(560f, 188f, 4, 7, mirrored = true)
        assertEquals(560 - plan.cover.right, turned.cover.left, 0.01f)
        assertEquals(560 - plan.band!!.right, turned.band!!.left, 0.01f)
        assertEquals(560 - plan.title!!.left, turned.title!!.right, 0.01f)
        assertEquals(560 - plan.rows[1].touch.left, turned.rows[1].touch.right, 0.01f)
    }

    @Test
    fun `a look stored before this style is the Material one`() {
        val old = OutsideLook.parse("""{"shape":"circle"}""")
        assertFalse(old.mornye)
        assertFalse(OutsideLook.parse(null).mornye)
        val mornye = OutsideLook.parse("""{"shape":"circle","style":"mornye","accent":4294914867}""")
        assertTrue(mornye.mornye)
        assertEquals(0xffff3333.toInt(), mornye.accent)
        assertFalse(mornye.drawsLike(old))
        assertTrue(mornye.drawsLike(mornye.copy(downloads = false)))
    }

    @Test
    fun `entries without a place or an id cannot be played`() {
        val state = JSONObject(
            """{"next":[{"title":"One","artist":"A","cover":"c"},{"title":"Two","artist":"B","cover":"d","at":0}],
            "recent":[{"kind":"album","title":"Three","detail":"","cover":"e","id":"7:x"},{"title":"Four"}]}""",
        )
        assertEquals(listOf(null, "queue:0"), MornyePlayer.next(state).map { it.command })
        assertEquals(listOf("recent:7:x", null), MornyePlayer.recent(state).map { it.command })
        assertTrue(MornyePlayer.recent(JSONObject()).isEmpty())
    }

    @Test
    fun `only commands that name something are accepted`() {
        for (command in listOf("toggle", "next", "queue:0", "queue:12", "recent:album:1", "recent:x y")) {
            assertTrue(command, isPlayerWidgetCommand(command))
        }
        for (command in listOf("", "open", "queue:", "queue:-1", "queue:x", "12", "recent:", "recent")) {
            assertFalse(command, isPlayerWidgetCommand(command))
        }
    }
}
