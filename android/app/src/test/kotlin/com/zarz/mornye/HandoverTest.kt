package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import xyz.luan.audioplayers.player.Handover

class HandoverTest {
    /** A clock in milliseconds that runs what is due. */
    private class Clock {
        var now = 0L
        private val due = mutableListOf<Pair<Long, () -> Unit>>()

        fun later(delay: Long, action: () -> Unit) {
            due += now + delay to action
        }

        fun run(until: Long) {
            while (true) {
                val next = due.filter { it.first <= until }.minByOrNull { it.first } ?: break
                due -= next
                now = maxOf(now, next.first)
                next.second()
            }
            now = until
        }
    }

    private class Song(
        private val clock: Clock,
        private var place: Int = 0,
        private val length: Int = 200_000,
        private val latency: Int = 0,
        private var firstLatency: Int = 0,
    ) : Handover.Side {
        private var since: Long? = null
        private var silence = 0
        val seeks = mutableListOf<Int>()

        override fun start() {
            since = clock.now
            silence = latency + firstLatency
            firstLatency = 0
        }

        override fun pause() {
            place = getCurrentPosition()
            since = null
        }

        override fun getCurrentPosition(): Int =
            place + (since?.let { (clock.now - it - silence).coerceAtLeast(0).toInt() } ?: 0)

        override fun getDuration(): Int = length
        override fun isSounding() = since != null
        override fun seekTo(position: Int) {
            seeks += position
            place = position
            if (since != null) since = clock.now
        }
    }

    private inner class Case(place: Int, length: Int = 200_000) {
        val clock = Clock()
        val current = Song(clock, place, length)
        val following = Song(clock, latency = 30, firstLatency = 250)
        var wanted = true
        var takenAt: Int? = null
        var ends = mutableListOf<Boolean>()
        val handover = Handover(
            current,
            following,
            wanted = { wanted },
            later = clock::later,
            take = { sounding ->
                takenAt = current.getCurrentPosition()
                if (sounding) following.start()
            },
            end = { ends += it },
        )
    }

    @Test
    fun theCopyGoesOnWhereTheSongIs() = Case(30_000).run {
        current.start()
        clock.run(80)
        handover.opened()
        assertEquals(listOf(31_080), following.seeks)
        clock.run(180)
        assertTrue(handover.arrived())
        clock.run(1500)
        // Its first, silent run took it a little further.
        val met = requireNotNull(takenAt) + Handover.START
        assertTrue("met at $met", met in 31_080..31_100)
        assertEquals(listOf(true), ends)
        assertFalse("the next song belongs to the player", handover.opened())
        // No more than a few milliseconds apart from where the song would be.
        assertTrue(kotlin.math.abs(following.getCurrentPosition() - 31_500) <= 15)
    }

    @Test
    fun aPausedSongStaysPausedAtItsPlace() = Case(12_345).run {
        handover.opened()
        handover.arrived()
        assertEquals(12_345, following.getCurrentPosition())
        assertFalse(following.isSounding())
        assertEquals(listOf(true), ends)
    }

    @Test
    fun aSeekWhileTheCopyOpensIsFollowed() = Case(30_000).run {
        current.start()
        handover.opened()
        clock.run(100)
        current.seekTo(90_000)
        handover.arrived()
        clock.run(500)
        assertEquals(listOf(31_000), following.seeks.take(1))
        assertTrue(following.seeks.last() > 91_000)
        handover.arrived()
        clock.run(2100)
        assertEquals(listOf(true), ends)
        assertTrue(kotlin.math.abs(following.getCurrentPosition() - 92_000) <= 15)
    }

    @Test
    fun aPauseDuringTheSilentRunIsFollowed() = Case(30_000).run {
        current.start()
        handover.opened()
        clock.run(100)
        handover.arrived()
        clock.run(200)
        current.pause()
        clock.run(400)
        handover.arrived()
        assertEquals(30_200, following.getCurrentPosition())
        assertFalse(following.isSounding())
        assertEquals(listOf(true), ends)
    }

    @Test
    fun aPauseWhileTheCopyOpensIsFollowed() = Case(30_000).run {
        current.start()
        handover.opened()
        clock.run(100)
        current.pause()
        handover.arrived()
        handover.arrived()
        assertEquals(30_100, following.getCurrentPosition())
        assertFalse(following.isSounding())
        assertEquals(listOf(true), ends)
    }

    @Test
    fun anotherSongEndsIt() = Case(30_000).run {
        current.start()
        handover.opened()
        wanted = false
        handover.arrived()
        assertEquals(listOf(false), ends)
        assertEquals(null, takenAt)
        assertFalse("later seeks belong to the player", handover.arrived())
    }

    @Test
    fun aCopyThatCannotBeOpenedLeavesTheSongAlone() = Case(30_000).run {
        current.start()
        assertTrue(handover.fail())
        assertEquals(listOf(false), ends)
        assertFalse(handover.fail())
    }

    @Test
    fun theLastMomentsPlayOutFirst() = Case(199_400).run {
        current.start()
        handover.opened()
        assertEquals(emptyList<Int>(), following.seeks)
        clock.run(500)
        assertEquals(emptyList<Boolean>(), ends)
        clock.run(900)
        assertEquals(listOf(false), ends)
    }
}
