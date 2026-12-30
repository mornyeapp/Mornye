package xyz.luan.audioplayers.player

import kotlin.math.abs

/**
 * Lets [following] go on with a copy of the song [current] plays. It seeks a little ahead, runs
 * for a moment without sound and starts when [current] gets there, because the first start of a
 * player takes long. Every call comes from the playback thread.
 */
class Handover(
    private val current: Side,
    private val following: Side,
    /** False once the song, or the player that has it, has changed. */
    private val wanted: () -> Boolean,
    private val later: (Long, () -> Unit) -> Unit,
    /** Makes [following] the player in use and starts it when the song is heard. */
    private val take: (sounding: Boolean) -> Unit,
    /** Called once, with whether [following] is the player in use. */
    private val end: (taken: Boolean) -> Unit,
) {
    interface Side {
        fun getCurrentPosition(): Int
        fun getDuration(): Int?
        fun isSounding(): Boolean
        fun seekTo(position: Int)
        fun start()
        fun pause()
    }

    private var target = 0
    private var aims = 0
    private var warm = false
    private var taken = false
    private var ended = false

    /** Whether the prepared source belonged to the handover, not to a later song. */
    fun opened(): Boolean {
        if (taken || ended) return false
        attempt { aim() }
        return true
    }

    /** Whether the seek belonged to the handover. */
    fun arrived(): Boolean {
        if (taken || ended) return false
        attempt { meet() }
        return true
    }

    /** Whether the failure is settled: until it takes over, [following] is not needed. */
    fun fail(): Boolean {
        if (taken || ended) return false
        finish()
        return true
    }

    /** A player that failed meanwhile refuses every question. */
    private fun attempt(step: () -> Unit) {
        try {
            step()
        } catch (_: IllegalStateException) {
            finish()
        }
    }

    private fun after(delay: Long, step: () -> Unit) = later(delay) { attempt(step) }

    private fun aim() {
        if (!wanted()) return finish()
        aims++
        val position = current.getCurrentPosition()
        val rest = (current.getDuration() ?: Int.MAX_VALUE) - position
        if (current.isSounding() && rest <= LEAD * 2) {
            // Too close to the end to meet: the file is free once the song is over.
            return after(rest + SOUND_WAIT) { finish() }
        }
        target = position + if (current.isSounding()) LEAD else 0
        following.seekTo(target)
    }

    private fun meet() {
        if (!wanted()) return finish()
        val ahead = target - current.getCurrentPosition()
        val sounding = current.isSounding()
        when {
            sounding && !warm -> {
                following.start()
                warmUp(0)
            }
            !sounding && abs(ahead) <= NEAR -> {
                taken = true
                take(false)
                finish()
            }
            sounding && ahead in 0..START -> {
                taken = true
                take(true)
                listen(0)
            }
            sounding && ahead in START..LEAD -> after((ahead - START).toLong()) { meet() }
            // Paused, moved or slow to open: look again from where the song is now.
            aims < MAX_AIMS -> aim()
            else -> finish()
        }
    }

    /** The volume of [following] is still zero. */
    private fun warmUp(waited: Long) {
        if (!wanted()) return finish()
        if (waited < WARM_WAIT && current.isSounding() && following.getCurrentPosition() <= target) {
            return after(STEP) { warmUp(waited + STEP) }
        }
        warm = true
        following.pause()
        target = following.getCurrentPosition()
        meet()
    }

    /** [current] plays until [following] is heard, so there is no hole between them. */
    private fun listen(waited: Long) {
        if (waited >= SOUND_WAIT || !wanted() || following.getCurrentPosition() > target) return finish()
        after(STEP) { listen(waited + STEP) }
    }

    private fun finish() {
        if (ended) return
        ended = true
        end(taken)
    }

    companion object {
        /** Milliseconds the second player gets to be ready. */
        const val LEAD = 1000

        /** A player that has run before is heard about this long after its start. */
        const val START = 40
        const val NEAR = 60
        const val STEP = 10L
        const val SOUND_WAIT = 200L
        const val WARM_WAIT = 700L
        const val MAX_AIMS = 5
    }
}
