package com.zarz.mornye

import com.zarz.mornye.MainThreadStall.Step
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MainThreadWatchdogTest {
    @Test
    fun anAnsweringMainThreadIsOnlyPinged() {
        val stall = MainThreadStall()
        assertEquals(Step.Ping, stall.tick(0, answered = true))
        assertEquals(Step.Ping, stall.tick(2000, answered = true))
        assertEquals(Step.Ping, stall.tick(4000, answered = true))
    }

    @Test
    fun aSilentMainThreadIsNotedOnceAtEachMark() {
        val stall = MainThreadStall()
        assertEquals(Step.Ping, stall.tick(0, answered = true))
        assertEquals(Step.Wait, stall.tick(2000, answered = false))
        assertEquals(Step.Wait, stall.tick(4000, answered = false))
        assertEquals(Step.Record(6000), stall.tick(6000, answered = false))
        assertEquals(Step.Wait, stall.tick(8000, answered = false))
        assertEquals(Step.Wait, stall.tick(10000, answered = false))
        assertEquals(Step.Wait, stall.tick(12000, answered = false))
        assertEquals(Step.Wait, stall.tick(14000, answered = false))
        assertEquals(Step.Record(16000), stall.tick(16000, answered = false))
        assertEquals(Step.Wait, stall.tick(18000, answered = false))
        // Answering again starts over, so a later stall is noted too.
        assertEquals(Step.Ping, stall.tick(20000, answered = true))
        assertEquals(Step.Wait, stall.tick(22000, answered = false))
        assertEquals(Step.Wait, stall.tick(24000, answered = false))
        assertEquals(Step.Record(6000), stall.tick(26000, answered = false))
    }

    @Test
    fun aFrozenOrStarvedProcessIsNotAStall() {
        val stall = MainThreadStall()
        assertEquals(Step.Ping, stall.tick(0, answered = true))
        assertEquals(Step.Wait, stall.tick(2000, answered = false))
        // The watchdog itself woke a minute late: nothing ran meanwhile.
        assertEquals(Step.Ping, stall.tick(62000, answered = false))
        assertEquals(Step.Wait, stall.tick(64000, answered = false))
        assertEquals(Step.Wait, stall.tick(66000, answered = false))
        assertEquals(Step.Record(6000), stall.tick(68000, answered = false))
    }

    @Test
    fun theNoteLeadsWithTheMainThreadAndCutsLongStacks() {
        val main = Thread({}, "main")
        val worker = Thread({}, "worker")
        val frame = { name: String -> StackTraceElement("com.example.Player", name, "Player.kt", 7) }
        val text = MainThreadWatchdog.describe(
            15000,
            main,
            mapOf(
                worker to Array(20) { frame("work$it") },
                main to arrayOf(frame("waitForLock"), frame("onStartCommand")),
                Thread({}, "idle") to emptyArray(),
            ),
        )
        val lines = text.lines()
        assertEquals("Main thread did not answer for 15 s (noted by the app)", lines[0])
        assertEquals("\"main\" NEW", lines[1])
        assertEquals("  at com.example.Player.waitForLock(Player.kt:7)", lines[2])
        assertEquals("  at com.example.Player.onStartCommand(Player.kt:7)", lines[3])
        assertTrue(text.contains("Other threads (1):\n\"worker\" NEW\n  at com.example.Player.work0(Player.kt:7)"))
        assertTrue(text.contains("  at com.example.Player.work13(Player.kt:7)\n  ... 6 more\n"))
        assertTrue(!text.contains("work14"))
        assertTrue(!text.contains("idle"))
    }

    @Test
    fun aStallJoinsOnlyTheUnresponsiveExitOfItsOwnSession() {
        val stall = JSONObject()
            .put("session_started_at", 1000L)
            .put("timestamp", 50_000L)
            .put("trace", "Main thread did not answer")
        assertEquals("Main thread did not answer", AppCrashReporter.stallForExit(stall, 1000L, 70_000L))
        // The dialog can wait minutes for the user's answer.
        assertEquals("Main thread did not answer", AppCrashReporter.stallForExit(stall, 1000L, 50_000L + 9 * 60_000L))
        assertNull(AppCrashReporter.stallForExit(stall, 1000L, 50_000L + 11 * 60_000L))
        // An earlier session's stall, or one after the exit, is another story.
        assertNull(AppCrashReporter.stallForExit(stall, 2000L, 70_000L))
        assertNull(AppCrashReporter.stallForExit(stall, 1000L, 40_000L))
        assertNull(AppCrashReporter.stallForExit(null, 1000L, 70_000L))
        assertNull(AppCrashReporter.stallForExit(JSONObject(stall.toString()).put("trace", ""), 1000L, 70_000L))
    }
}
