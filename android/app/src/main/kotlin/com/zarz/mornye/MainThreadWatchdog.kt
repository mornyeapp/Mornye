package com.zarz.mornye

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Decides when the main thread counts as stuck. The watchdog thread asks
 * once per [tickMs] whether the main thread answered its last ping.
 */
internal class MainThreadStall(
    private val tickMs: Long = 2000L,
    private val marks: List<Long> = listOf(5000L, 15000L),
) {
    internal sealed interface Step {
        /** Send the main thread a new ping. */
        object Ping : Step

        /** The ping is still unanswered; nothing to note yet. */
        object Wait : Step

        /** Note the main thread's stack: it has not answered for [blockedMs]. */
        data class Record(val blockedMs: Long) : Step
    }

    private var pingedAt = -1L
    private var lastTick = -1L
    private var recorded = 0

    fun tick(now: Long, answered: Boolean): Step {
        // A tick that came late means this thread did not run either: the
        // process was frozen or starved, and the main thread is not to blame.
        val late = lastTick >= 0 && now - lastTick > tickMs + LATE_MS
        lastTick = now
        if (late || answered || pingedAt < 0) {
            pingedAt = now
            recorded = 0
            return Step.Ping
        }
        val blocked = now - pingedAt
        if (recorded < marks.size && blocked >= marks[recorded]) {
            recorded++
            return Step.Record(blocked)
        }
        return Step.Wait
    }

    private companion object {
        const val LATE_MS = 1500L
    }
}

/**
 * Notes where the main thread is stuck, for the crash report. Android's own
 * stack dump of an unresponsive app can fail, which leaves the report
 * without a single frame.
 */
internal object MainThreadWatchdog {
    private const val TICK_MS = 2000L
    private const val MAX_MAIN_FRAMES = 80
    private const val MAX_THREADS = 48
    private const val MAX_THREAD_FRAMES = 14
    private val started = AtomicBoolean(false)

    fun start() {
        if (!started.compareAndSet(false, true)) return
        val looper = Looper.getMainLooper()
        val main = Handler(looper)
        val answered = AtomicBoolean(true)
        val pong = Runnable { answered.set(true) }
        val stall = MainThreadStall(TICK_MS)
        Thread({
            while (true) {
                try {
                    val step = stall.tick(SystemClock.uptimeMillis(), answered.get())
                    if (step is MainThreadStall.Step.Ping) {
                        answered.set(false)
                        main.post(pong)
                    } else if (step is MainThreadStall.Step.Record) {
                        AppCrashReporter.recordMainThreadStall(
                            step.blockedMs,
                            describe(step.blockedMs, looper.thread, Thread.getAllStackTraces()),
                        )
                    }
                    Thread.sleep(TICK_MS)
                } catch (_: InterruptedException) {
                    return@Thread
                } catch (_: Throwable) {
                    // Diagnostics must never take the app down.
                }
            }
        }, "main-thread-watchdog").apply {
            isDaemon = true
            priority = Thread.MIN_PRIORITY
            start()
        }
    }

    /** The main thread's stack first, then the busiest other threads, cut short. */
    fun describe(
        blockedMs: Long,
        main: Thread,
        stacks: Map<Thread, Array<StackTraceElement>>,
    ): String = buildString {
        append("Main thread did not answer for ").append(blockedMs / 1000).append(" s (noted by the app)\n")
        append('"').append(main.name).append("\" ").append(main.state).append('\n')
        appendFrames(stacks[main] ?: main.stackTrace, MAX_MAIN_FRAMES)
        val others = stacks.entries
            .filter { it.key !== main && it.key !== Thread.currentThread() && it.value.isNotEmpty() }
            // Threads holding or waiting for a lock say the most about a stall.
            .sortedBy { if (it.key.state == Thread.State.BLOCKED) 0 else 1 }
        append("\nOther threads (").append(others.size).append("):\n")
        for ((thread, frames) in others.take(MAX_THREADS)) {
            append('"').append(thread.name).append("\" ").append(thread.state).append('\n')
            appendFrames(frames, MAX_THREAD_FRAMES)
        }
    }

    private fun StringBuilder.appendFrames(frames: Array<StackTraceElement>, limit: Int) {
        for (frame in frames.take(limit)) append("  at ").append(frame).append('\n')
        if (frames.size > limit) append("  ... ").append(frames.size - limit).append(" more\n")
    }
}
