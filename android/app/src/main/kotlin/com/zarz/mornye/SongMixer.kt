package com.zarz.mornye

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CancellationException
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** How loud each part of a song plays, 1 for the way it was mixed. */
internal data class PartLevels(
    val vocals: Double = 1.0,
    val drums: Double = 1.0,
    val bass: Double = 1.0,
    val other: Double = 1.0,
) {
    val changesSong: Boolean get() = minOf(vocals, drums, bass, other) < 1.0

    /** What drums, bass, vocals and the rest are multiplied by, in the order of the engine. */
    fun gains() = floatArrayOf(gain(drums), gain(bass), gain(vocals), gain(other))

    companion object {
        /** Sliders move evenly for the ear. */
        fun gain(level: Double): Float =
            if (level.isFinite()) level.coerceIn(0.0, 1.0).pow(1.5).toFloat() else 1f
    }
}

/** What the listener asked for. Without a [model] the song plays whole. */
internal data class PartsOrder(
    val levels: PartLevels = PartLevels(),
    val armed: Boolean = false,
    val model: String? = null,
) {
    /** Whether anything needs the parts. */
    val wanted: Boolean get() = model != null && (armed || levels.changesSong)

    companion object {
        fun parse(call: (String) -> Any?): PartsOrder {
            fun level(name: String) = (call(name) as? Number)?.toDouble() ?: 1.0
            return PartsOrder(
                PartLevels(level("vocals"), level("drums"), level("bass"), level("other")),
                call("armed") == true,
                (call("model") as? String)?.takeIf { it.isNotEmpty() },
            )
        }
    }
}

/** Decoded frames: a left and a right 32-bit float each, little-endian. */
internal class SongBlock(frames: Int) {
    val bytes = ByteArray(frames * FRAME_BYTES)
    val data: ByteBuffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    val capacity = frames

    /** The place of the first frame in the song. */
    var place = 0L
    var frames = 0

    companion object {
        const val FRAME_BYTES = 8
    }
}

/** Decodes one song ahead of the player, from one place on. */
internal interface PartsReader : AutoCloseable {
    /** Known once [next] returned a block. */
    val sampleRate: Int
    val channels: Int

    /** Whether times are those of the samples, wherever reading began. */
    val exact: Boolean

    /** Waits for the next frames; null at the end. Throws when the song cannot be read or after [close]. */
    fun next(): SongBlock?
    fun recycle(block: SongBlock)
    fun pause(paused: Boolean)
}

/** Takes one song apart from one place on, see `song_parts.rs`. */
internal interface SongPartsEngine : AutoCloseable {
    fun push(frames: ByteArray)
    fun end()
    val fed: Boolean

    /** Drums, bass and vocals, left and right, or null when stopped. */
    fun next(hurry: Boolean): ByteArray?
    fun stop()
}

/** Opens what a [SongMixer] needs. Both may throw. */
internal interface SongMixerSource {
    /** Reads from [fromMs] on. What comes before [neededMs] may be left out. */
    fun read(fromMs: Long, neededMs: Long): PartsReader
    fun engine(model: String, sampleRate: Int): SongPartsEngine
}

/**
 * How much of a song passes until the parts at a new place are there, in
 * seconds. It is a matter of the device, so every song learns from the last.
 */
internal class PartsLag {
    @Volatile
    var seconds = 1.0

    companion object {
        val device = PartsLag()
    }
}

/**
 * Turns parts of one song down.
 *
 * A worker decodes the song a second time, ahead of the player, and lets the
 * engine take its parts out. [mix] then puts the song and those parts
 * together at the same place of the song, however late the parts come.
 *
 * [admits] and [mix] run on the playback thread: they neither wait nor, once
 * the block size is known, allocate.
 */
internal class SongMixer(
    private val source: SongMixerSource,
    startMs: Long,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val lag: PartsLag = PartsLag.device,

    /** Whether the song moves on, or will as soon as a jump has landed. */
    private val playing: () -> Boolean = { false },
    /** The song is through, or cannot be taken apart: the next one can begin. */
    private val onIdle: () -> Unit = {},
) : AutoCloseable {
    enum class State(val label: String) {
        /** Nothing asked for: the song plays as it is. */
        OFF("off"),

        /** The parts at this place are not there yet. */
        PREPARING("preparing"),
        READY("ready"),

        /** This song cannot be taken apart. */
        UNAVAILABLE("unavailable"),

        /** The device takes longer than the song lasts. */
        SLOW("slow"),
    }

    /** What the worker knows of the song. Written at places the player has not reached. */
    private class Rings(val rate: Int, val channels: Int) {
        val capacity = (SECONDS * rate / PROBE_STEP) * PROBE_STEP.toLong()
        val parts = Array(PARTS) { ShortArray((capacity * channels).toInt()) }

        /** Every n-th left sample of the song, to check that both decodes agree. */
        val probe = FloatArray((capacity / PROBE_STEP).toInt())

        fun index(place: Long) = (place % capacity).toInt()
        fun probeIndex(place: Long) = (place % capacity).toInt() / PROBE_STEP
    }

    private val lock = ReentrantLock()
    private val wake = Semaphore(0)

    // Guarded by `lock`.
    private var order = PartsOrder()
    private var gains = PartLevels().gains()
    private var engine: SongPartsEngine? = null
    private var reader: PartsReader? = null
    private var closed = false
    private var failure: State? = null
    private var working = false
    private var finished = false
    private var rate = 0
    private var channels = 0
    private var rings: Rings? = null

    /** The place the player reached, as the worker counts. Below 0 it stands at [atMs]. */
    private var playhead = -1L
    private var atMs = max(0, startMs)

    /** Whether the worker should start again: from [startMs], for a player at [askedMs]. */
    private var restarting = false
    private var askedMs = atMs
    private var startMs = atMs

    /** Whether that is because the song overtook the worker. */
    private var behind = false

    /** A jump nobody has played from yet. */
    private var landing = false

    /** The newest seek of the player, which the worker repeats to the letter. */
    private var soughtMs = atMs

    /** Where the player began to read, below 0 until it is told. */
    private var origin = -1L

    /** What [rings] hold, as places in the song, and where the song ends. */
    private var from = 0L
    private var to = 0L
    private var end = Long.MAX_VALUE

    /** What a place of the player adds up to for the worker, when their clocks differ. */
    private var shift = 0L

    @Volatile
    private var mismatched = false
    private var misses = 0

    /** Counts the runs of the worker: a comparison with an older one is void. */
    private var run = 0

    // Playback thread only.
    private var song = 1f
    private val added = FloatArray(PARTS)
    private val target = FloatArray(PARTS)
    private var trim = 1f
    private var samples = FloatArray(0)
    private var seenGains = gains
    private var seenWanted = false
    private var seenFrom = 0L
    private var seenTo = 0L
    private var seenEnd = Long.MAX_VALUE
    private var seenShift = 0L
    private var seenRun = 0
    private var seenRings: Rings? = null
    private var holdUntil = 0L
    private var noise = 0x2545F491

    /** The left channel of the player, collected to find [shift]. */
    private val sample = FloatArray(SAMPLE)
    private var sampleSize = 0
    private var samplePlace = 0L

    @Volatile
    private var comparing = false

    fun set(next: PartsOrder) {
        lock.withLock {
            if (next == order) return
            val model = order.model
            order = next
            gains = next.levels.gains()
            if (model != null && next.model != null && model != next.model) {
                failure = null
                if (working) restart(playheadMs(), false)
            }
        }
        work()
    }

    /** The player jumps to [positionMs]. */
    fun sought(positionMs: Long) = lock.withLock {
        soughtMs = max(0, positionMs)
        landing = true
        // Before the first block nothing else tells where the player stands.
        if (playhead < 0 || !working) {
            atMs = soughtMs
            playhead = -1
            if (working && abs(atMs - askedMs) > 20) restart(atMs, true)
        }
    }

    /**
     * The player reads the song from [positionMs] on. A jump to what it has
     * read already does not come here. See [exactTimes].
     */
    fun readFrom(positionMs: Long) {
        lock.withLock {
            if (origin == positionMs) return
            origin = positionMs
            if (!working || exactTimes || restarting) return
            restart(if (landing) soughtMs else playheadMs(), landing)
        }
        wake.release()
    }

    override fun close() {
        lock.withLock {
            closed = true
            engine?.stop()
            reader?.close()
        }
        wake.release()
    }

    /** Whether the worker has nothing left to do for this song. */
    val idle: Boolean get() = lock.withLock { finished || failure != null }

    val state: State
        get() = lock.withLock {
            failure ?: when {
                !order.wanted -> State.OFF
                rings != null && !mismatched && near(if (playhead < 0) askedMs * rate / 1000 else playhead) -> State.READY
                else -> State.PREPARING
            }
        }

    /**
     * How loud drums, bass, vocals and the rest are around [positionMs],
     * from 0 to about 0.4, before the levels turn them down.
     */
    fun loudness(positionMs: Long): FloatArray {
        val sums = FloatArray(PARTS + 1)
        val held: Rings
        val end: Long
        val start: Long
        lock.withLock {
            held = rings ?: return sums
            end = (positionMs * held.rate / 1000 + shift) / PROBE_STEP * PROBE_STEP
            start = end - held.rate / 20 / PROBE_STEP * PROBE_STEP
            if (mismatched || start < from || end > to) return sums
        }
        var place = start
        while (place < end) {
            var rest = held.probe[held.probeIndex(place)]
            for (part in 0 until PARTS) {
                val value = held.parts[part][held.index(place) * held.channels] * FROM_SHORT
                rest -= value
                sums[part] += value * value
            }
            sums[PARTS] += rest * rest
            place += PROBE_STEP
        }
        val count = (end - start) / PROBE_STEP
        for (index in sums.indices) sums[index] = sqrt(sums[index] / count)
        return sums
    }

    /** Whether the parts at [place] are known. Call with the lock held. */
    private fun holds(place: Long) = (place in from until to) || (to == end && place >= end)

    /** The same, or a block before they begin: a decoder starts at the next whole frame. */
    private fun near(place: Long) = holds(place) || (place < from && holds(place + rate / 10))

    private fun playheadMs() = if (playhead < 0 || rate == 0) atMs else playhead * 1000 / rate

    /** Whether the parts come soon enough for a jump to wait for them. */
    private val waits get() = order.levels.changesSong && lag.seconds <= PATIENCE_MS / 1000.0

    /**
     * Chooses where the next run starts for a player at [ms]. While the song
     * moves on that is where it will be once the first parts are there.
     * Call with the lock held.
     */
    private fun aim(ms: Long, jumped: Boolean) {
        askedMs = max(0, ms)
        val ahead = playing() && !(jumped && waits)
        startMs = askedMs + if (ahead) (900 * lag.seconds).toLong() else 0
    }

    /** Call with the lock held. */
    private fun restart(ms: Long, jumped: Boolean) {
        aim(ms, jumped)
        restarting = true
        engine?.stop()
        reader?.close()
    }

    /**
     * Whether what the worker does is of no use to a player at [playhead].
     * As long as the song just moves on, the piece in work still helps, and
     * a run that started ahead is reached. Call with the lock held.
     */
    private fun lost(jumped: Boolean): Boolean {
        val tolerance = rate / 10
        if (playhead >= to) {
            if (to == end) return false
            return playhead > to + if (jumped) rate / 2L else (PIECE * rate).toLong()
        }
        if (!jumped || playhead >= from - tolerance) return false
        // Between the place asked for and the start of a run on its way.
        return to > from || playhead < askedMs * rate / 1000 - tolerance
    }

    // Playback thread.

    /**
     * Whether the block at [position] may play. After a jump it waits a
     * moment for the parts, so a part turned down is not let through.
     */
    fun admits(position: Long, sampleRate: Int, channelCount: Int, jumped: Boolean): Boolean {
        if (!jumped) return true
        if (!lock.tryLock()) return false
        try {
            if (!observe(position, sampleRate, channelCount, true)) return true
            if (!waits) return true
            val place = position + shift
            if (!restarting) {
                if (place < from - rate / 10) return true
                if (rings != null && near(place) && holds(place + rate * MARGIN_MS / 1000)) return true
            }
            val time = now()
            if (holdUntil == 0L) holdUntil = time + PATIENCE_MS
            return time >= holdUntil
        } finally {
            lock.unlock()
        }
    }

    /** Follows the player. False when nobody wants the parts. Call with the lock held. */
    private fun observe(position: Long, sampleRate: Int, channelCount: Int, jumped: Boolean): Boolean {
        if (rate == 0) {
            rate = sampleRate
            channels = channelCount
            from = startMs * rate / 1000
            to = from
        }
        if (channelCount !in 1..2 || rate != sampleRate || channels != channelCount) {
            if (failure == null) fail(State.UNAVAILABLE)
        }
        playhead = position + shift
        landing = false
        if (failure != null || !order.wanted) return false
        if (working && !restarting && lost(jumped)) {
            val ms = position * 1000 / rate
            behind = !jumped
            // The same seek leads to the same frame in both decodes.
            restart(if (jumped && ms - soughtMs in -20L..200L) soughtMs else playheadMs(), jumped)
            wake.release()
        }
        return true
    }

    /**
     * Mixes the frames of [input], which starts at [position], into
     * [output]. False, with nothing written, when the song plays as it is.
     * Never moves [input].
     */
    fun mix(
        input: ByteBuffer,
        output: ByteBuffer,
        encoding: PcmEncoding,
        position: Long,
        sampleRate: Int,
        channelCount: Int,
        jumped: Boolean,
    ): Boolean {
        val width = encoding.bytes * channelCount
        val frames = input.remaining() / width
        if (frames == 0 || input.remaining() % width != 0) return false
        holdUntil = 0
        if (lock.tryLock()) {
            try {
                seenWanted = observe(position, sampleRate, channelCount, jumped)
                seenGains = if (seenWanted) gains else WHOLE
                seenRings = rings
                seenFrom = from
                seenTo = to
                seenEnd = end
                seenShift = shift
                seenRun = run
            } finally {
                lock.unlock()
            }
            if (seenWanted) wake.release()
        }
        val held = seenRings
        val settled = song == 1f && trim == 1f && added.all { it == 0f }
        if (settled && !seenWanted) return false

        if (samples.size < frames * channelCount) samples = FloatArray(frames * channelCount)
        encoding.read(input, samples, frames * channelCount)

        val place = position + seenShift
        val first = maxOf(place, seenFrom, 0)
        val last = min(place + frames, seenTo)
        val known = held != null && last > first && held.channels == channelCount &&
            agrees(held, place, first, last, frames, channelCount, jumped)
        val rest = seenGains[PARTS]
        if (settled && rest == 1f && seenGains.all { it == 1f }) return false

        // Without the parts only the whole song can be turned down. Where
        // they end early their share fades out before they do.
        val whole = known && (last == place + frames || last == seenEnd)
        for (part in 0 until PARTS) target[part] = if (whole) seenGains[part] - rest else 0f
        if (jumped || !known) target.copyInto(added)
        if (jumped) song = rest
        val slope = min(frames, SLOPE)
        val step = (rest - song) / slope
        var gain = song
        var index = 0
        for (frame in 0 until frames) {
            if (frame < slope) gain += step else gain = rest
            for (channel in 0 until channelCount) samples[index++] *= gain
        }
        if (known) {
            val offset = (first - place).toInt()
            val length = (last - first).toInt()
            val fade = if (whole) min(length, SLOPE) else length
            for (part in 0 until PARTS) {
                if (added[part] == 0f && target[part] == 0f) continue
                add(held, part, first, offset * channelCount, length, fade)
            }
        }
        song = rest
        target.copyInto(added)
        limit(frames, channelCount, sampleRate)
        write(encoding, output, frames * channelCount)
        return true
    }

    /** Adds a part from [place] on, its gain moving over the first [fade] frames. */
    private fun add(held: Rings, part: Int, place: Long, at: Int, frames: Int, fade: Int) {
        val ring = held.parts[part]
        val channelCount = held.channels
        val goal = target[part] * FROM_SHORT
        var gain = added[part] * FROM_SHORT
        val step = (goal - gain) / fade
        var from = held.index(place) * channelCount
        var index = at
        for (frame in 0 until frames) {
            if (frame < fade) gain += step else gain = goal
            for (channel in 0 until channelCount) samples[index++] += ring[from++] * gain
            if (from == ring.size) from = 0
        }
    }

    /** Some parts alone can be louder than the song was with all of them. */
    private fun limit(frames: Int, channelCount: Int, sampleRate: Int) {
        var peak = 0f
        for (index in 0 until frames * channelCount) peak = max(peak, abs(samples[index]))
        val needed = if (peak > CEILING) CEILING / peak else 1f
        val next = if (needed < trim) needed else min(needed, trim + frames.toFloat() / sampleRate)
        if (trim == 1f && next == 1f) return
        val ramp = min(frames, 64)
        val step = (next - trim) / ramp
        var value = trim
        var index = 0
        for (frame in 0 until frames) {
            if (frame < ramp) value += step else value = next
            for (channel in 0 until channelCount) {
                samples[index] = (samples[index] * value).coerceIn(-1f, 1f)
                index++
            }
        }
        trim = next
    }

    private fun write(encoding: PcmEncoding, output: ByteBuffer, count: Int) {
        if (encoding != PcmEncoding.PCM_16) return encoding.write(samples, output, count)
        // Triangular dither of one step hides the rounding.
        for (index in 0 until count) {
            val value = samples[index] * 32768f + random() - random()
            output.putShort(value.roundToInt().coerceIn(-32768, 32767).toShort())
        }
    }

    private fun random(): Float {
        noise = noise xor (noise shl 13)
        noise = noise xor (noise ushr 17)
        noise = noise xor (noise shl 5)
        return (noise ushr 8) / 16777216f
    }

    /**
     * Whether the player and the worker decoded the same sound here. A file
     * whose times differ would get a voice added instead of taken out.
     */
    private fun agrees(
        held: Rings, place: Long, first: Long, last: Long, frames: Int, channelCount: Int, jumped: Boolean,
    ): Boolean {
        var at = (first + PROBE_STEP - 1) / PROBE_STEP * PROBE_STEP
        var error = 0f
        var energy = 0f
        while (at < last) {
            val value = samples[(at - place).toInt() * channelCount]
            val difference = value - held.probe[held.probeIndex(at)]
            error += difference * difference
            energy += value * value
            at += PROBE_STEP
        }
        // Quiet places tell nothing.
        val agreed = energy <= 1e-5f || error <= energy * 0.1f
        if (agreed) {
            sampleSize = 0
            if (energy > 1e-5f && mismatched && lock.tryLock()) {
                mismatched = false
                misses = 0
                lock.unlock()
            }
        } else if (!comparing) {
            collect(place - seenShift, frames, channelCount, jumped)
        }
        return agreed
    }

    /** Collects what the player plays until it can be looked for in the other decode. */
    private fun collect(position: Long, frames: Int, channelCount: Int, jumped: Boolean) {
        if (jumped || samplePlace + sampleSize != position) sampleSize = 0
        if (sampleSize == 0) samplePlace = position
        val count = min(frames, SAMPLE - sampleSize)
        for (frame in 0 until count) sample[sampleSize + frame] = samples[frame * channelCount]
        sampleSize += count
        if (sampleSize < SAMPLE) return
        sampleSize = 0
        comparing = true
        val run = seenRun
        Thread({
            try {
                compare(run)
            } finally {
                comparing = false
            }
        }, "Mornye song compare").start()
    }

    /**
     * Finds where the worker has the sound the player just played. Times in
     * a file without an index, such as most MP3s, are estimates that depend
     * on where reading began.
     */
    private fun compare(run: Int) {
        val held: Rings
        val from: Long
        val to: Long
        val base: Long
        lock.withLock {
            held = rings ?: return
            if (run != this.run) return
            mismatched = true
            from = this.from
            to = this.to
            base = samplePlace + shift
        }
        var energy = 0f
        for (value in sample) energy += value * value
        energy /= PROBE_STEP
        if (energy < 1e-3f) return
        val range = held.rate * 3L / 2
        var best = energy * 0.05f
        var found: Long? = null
        for (distance in 0..range) {
            for (side in 0..1) {
                if (distance == 0L && side == 1) break
                val lag = if (side == 0) distance else -distance
                val start = base + lag
                if (start < from || start + SAMPLE > to) continue
                var at = (start + PROBE_STEP - 1) / PROBE_STEP * PROBE_STEP
                var error = 0f
                while (at < start + SAMPLE && error < best) {
                    val difference = sample[(at - start).toInt()] - held.probe[held.probeIndex(at)]
                    error += difference * difference
                    at += PROBE_STEP
                }
                if (error < best) {
                    best = error
                    found = lag
                }
            }
        }
        lock.withLock {
            if (run != this.run) return
            if (found != null) {
                shift += found
                mismatched = false
                misses = 0
            } else if (++misses >= MISSES) {
                fail(State.UNAVAILABLE)
            }
        }
    }

    // Worker.

    /** Starts the worker when there is something to do, or wakes it. */
    private fun work() {
        lock.withLock {
            if (!working && !closed && failure == null && order.wanted) {
                working = true
                restarting = false
                aim(playheadMs(), landing)
                Thread(::run, "Mornye song parts").start()
            }
        }
        wake.release()
    }

    /** Call with the lock held. */
    private fun fail(state: State) {
        failure = state
        engine?.stop()
        reader?.close()
        wake.release()
        onIdle()
    }

    private enum class Outcome { AGAIN, STOPPED, SLOW, FAILED }

    private fun run() {
        var failures = 0
        while (true) {
            val start: Long
            val model: String
            lock.withLock {
                val wanted = order.model.takeIf { order.wanted }
                if (closed || failure != null || wanted == null) {
                    working = false
                    return
                }
                model = wanted
                if (failures > 0 && !restarting) aim(playheadMs(), false)
                start = startMs
                restarting = false
                behind = false
                run++
                shift = 0
                mismatched = false
                misses = 0
                finished = false
                from = start * rate / 1000
                to = from
                end = Long.MAX_VALUE
            }
            val outcome = try {
                separate(start, model)
            } catch (_: CancellationException) {
                Outcome.AGAIN
            } catch (_: Exception) {
                Outcome.FAILED
            } catch (_: OutOfMemoryError) {
                Outcome.FAILED
            }
            lock.withLock {
                engine = null
                reader = null
                if (outcome == Outcome.SLOW && !closed) {
                    fail(State.SLOW)
                } else if (closed || restarting || outcome == Outcome.AGAIN || outcome == Outcome.STOPPED) {
                    // Stopping an engine or a reader makes them fail as well.
                    failures = 0
                } else if (++failures > 2) {
                    fail(State.UNAVAILABLE)
                }
            }
            if (failures > 0) wake.tryAcquire(200L * failures, TimeUnit.MILLISECONDS)
        }
    }

    /** Null while nothing changed since the worker began. Call with the lock held. */
    private fun interruption(): Outcome? = when {
        closed || failure != null || !order.wanted -> Outcome.STOPPED
        restarting -> Outcome.AGAIN
        else -> null
    }

    /**
     * Fills [rings] from [startMs] on, staying ahead of the player, until
     * another place is asked for or nobody wants the parts.
     */
    private fun separate(startMs: Long, model: String): Outcome {
        val exact: Boolean
        val sameStart: Long
        lock.withLock {
            exact = exactTimes
            sameStart = if (origin in 0..startMs) origin else startMs
            beganAt = now()
            beganFrom = playhead
            delivered = false
        }
        val neededMs = max(0, startMs - WARM_UP_MS)
        var opened = source.read(if (exact) neededMs else sameStart, neededMs)
        var current: SongPartsEngine? = null
        try {
            lock.withLock {
                interruption()?.let { return it }
                reader = opened
            }
            var block = opened.next() ?: return nothingLeft(startMs)
            if (exact && !opened.exact) {
                lock.withLock { exactTimes = false }
                if (sameStart != neededMs) {
                    opened.close()
                    opened = source.read(sameStart, neededMs)
                    lock.withLock {
                        interruption()?.let { return it }
                        reader = opened
                    }
                    block = opened.next() ?: return nothingLeft(startMs)
                }
            }
            val rate = opened.sampleRate
            if (opened.channels !in 1..2 || rate !in 8_000..384_000) return refuse()
            val useful = neededMs * rate / 1000
            while (block.place + block.frames <= useful) {
                opened.recycle(block)
                block = opened.next() ?: return nothingLeft(startMs)
            }
            val held = lock.withLock { rings }?.takeIf { it.rate == rate && it.channels == opened.channels }
                ?: Rings(rate, opened.channels)
            val engine = source.engine(model, rate)
            current = engine
            val start = max(startMs * rate / 1000, block.place)
            lock.withLock {
                if (this.rate != 0 && (this.rate != rate || channels != opened.channels)) return refuse()
                this.rate = rate
                channels = opened.channels
                rings = held
                from = start
                to = start
                this.engine = engine
                interruption()?.let { return it }
            }
            return fill(held, opened, engine, block, start)
        } finally {
            opened.close()
            current?.close()
        }
    }

    /** The run was to begin where the song has ended: its last moment stays whole. */
    private fun nothingLeft(startMs: Long): Outcome {
        if (startMs == 0L) return Outcome.FAILED
        lock.withLock {
            finished = true
            onIdle()
        }
        while (true) {
            lock.withLock { interruption()?.let { return it } }
            wake.tryAcquire(250, TimeUnit.MILLISECONDS)
            wake.drainPermits()
        }
    }

    /**
     * False once a file turned out to have estimated times. They count from
     * where reading began, so the worker begins at the player's [origin].
     * Guarded by `lock`.
     */
    private var exactTimes = true

    // Worker only: the time the engine took for how many frames. Kept when
    // reading starts anew, which is what falling behind leads to.
    private var busy = 0L
    private var made = 0L
    private var tries = 0

    // Worker only: seconds the last piece in a hurry took, and how many times
    // that one without hurry takes, 0 until there was one.
    private var hurried = 0.0
    private var ease = 0.0

    /**
     * Seconds to have in hand before a piece may take its time: it cannot be
     * hurried later. The first one is tried with as much as there ever is.
     */
    private val reserve: Double
        get() = max(HURRY, if (ease > 0) hurried * ease * 1.5 else min(hurried * 4, AHEAD - 0.5))

    // Worker only: when the run began, where the player was, and whether parts came.
    private var beganAt = 0L
    private var beganFrom = -1L
    private var delivered = false

    private fun refuse(): Outcome {
        lock.withLock { fail(State.UNAVAILABLE) }
        return Outcome.STOPPED
    }

    private fun fill(
        held: Rings, reader: PartsReader, engine: SongPartsEngine, opening: SongBlock, start: Long,
    ): Outcome {
        val rate = held.rate
        var block: SongBlock? = opening
        // The place of the next frame that enters the engine, and of the
        // next one that leaves it.
        var decoded = opening.place
        var place = decoded
        var finish = Long.MAX_VALUE
        var ended = false
        var paused = false
        while (true) {
            val player: Long
            lock.withLock {
                interruption()?.let { return it }
                player = if (playhead < 0) askedMs * rate / 1000 else playhead
                if (place >= finish && !finished) {
                    to = max(from, finish)
                    end = to
                    finished = true
                    onIdle()
                }
            }
            val lead = (place - player).toDouble() / rate
            if (place >= finish || lead > AHEAD) {
                if (!paused) reader.pause(true)
                paused = true
                wake.tryAcquire(250, TimeUnit.MILLISECONDS)
                wake.drainPermits()
                continue
            }
            if (paused) reader.pause(false)
            paused = false
            // What is about to be replaced, told before it is.
            lock.withLock { from = max(from, place + ((PIECE + 1) * rate).toLong() - held.capacity) }
            while (!ended && !engine.fed) {
                val next = block ?: reader.next()
                block = null
                if (next == null) {
                    ended = true
                    engine.end()
                    finish = decoded
                    break
                }
                keep(held, next, decoded)
                val size = next.frames * SongBlock.FRAME_BYTES
                engine.push(if (size == next.bytes.size) next.bytes else next.bytes.copyOf(size))
                decoded += next.frames
                reader.recycle(next)
            }
            if (place >= finish) continue
            val hurry = lead < reserve
            val clock = now()
            val parts = engine.next(hurry) ?: return overtaken(now() - clock, rate) ?: Outcome.FAILED
            val took = (now() - clock) / 1000.0
            if (hurry) hurried = took else if (hurried > 0) ease = max(1.0, took / hurried)
            val count = parts.size / (PARTS * 2 * 4)
            if (count == 0) return Outcome.FAILED
            store(held, parts, place, max(0, start - place).toInt(), count)
            place += count
            lock.withLock {
                if (!restarting && place > from) {
                    to = min(place, finish)
                    if (!delivered) {
                        delivered = true
                        val moved = if (beganFrom < 0) 0L else playhead - beganFrom
                        lag.seconds = max((now() - beganAt) / 1000.0, moved.toDouble() / rate)
                    }
                }
            }
            // The end of a song costs as much as a whole piece.
            val worth = max(count, (PIECE * rate).toInt())
            if (hurry && isSlow((took * 1000).toLong(), worth, rate)) return Outcome.SLOW
        }
    }

    /**
     * Counts [ms] of work for [count] frames, and tells whether the device
     * keeps up. Judged over two pieces: one slow moment is no verdict.
     */
    private fun isSlow(ms: Long, count: Int, rate: Int): Boolean {
        busy += ms
        made += count
        tries++
        if (tries >= 2 && busy > made * 800 / rate) return true
        if (made > rate * 26L) {
            busy /= 2
            made /= 2
        }
        return false
    }

    /**
     * What stopped a piece after [ms]. When the song was faster the time
     * still counts, or the next runs would come too late just the same.
     */
    private fun overtaken(ms: Long, rate: Int): Outcome? {
        val outcome: Outcome?
        lock.withLock {
            outcome = interruption()
            if (outcome != Outcome.AGAIN || !behind) return outcome
            if (!delivered) lag.seconds = max(lag.seconds, (now() - beganAt) / 1000.0)
        }
        return if (isSlow(ms, 0, rate)) Outcome.SLOW else outcome
    }

    /** Keeps every n-th sample of what is about to be taken apart. */
    private fun keep(held: Rings, block: SongBlock, place: Long) {
        var at = (max(0, place) + PROBE_STEP - 1) / PROBE_STEP * PROBE_STEP
        while (at < place + block.frames) {
            held.probe[held.probeIndex(at)] = block.data.getFloat((at - place).toInt() * SongBlock.FRAME_BYTES)
            at += PROBE_STEP
        }
    }

    private fun store(held: Rings, parts: ByteArray, place: Long, skipped: Int, count: Int) {
        val data = ByteBuffer.wrap(parts).order(ByteOrder.LITTLE_ENDIAN)
        for (part in 0 until PARTS) {
            val ring = held.parts[part]
            for (channel in 0 until held.channels) {
                var index = held.index(place + skipped) * held.channels + channel
                for (frame in skipped until count) {
                    val value = data.getFloat((frame * PARTS * 2 + part * 2 + channel) * 4)
                    ring[index] = (value * TO_SHORT).roundToInt().coerceIn(-32768, 32767).toShort()
                    index += held.channels
                    if (index >= ring.size) index -= ring.size
                }
            }
        }
    }

    companion object {
        /** Drums, bass and vocals. What they leave is the rest of the song. */
        const val PARTS = 3

        /** Seconds the worker stays ahead of the player. */
        private const val AHEAD = 10.0

        /** Seconds an engine hands out at once. */
        private const val PIECE = 6.8

        /** Seconds of the parts kept, a few of them behind the player. */
        private const val SECONDS = 21

        /** With less than this in hand the engine may use more of the processor. */
        private const val HURRY = 5.0

        /** How much of the song the engine likes to hear before the first place needed. */
        private const val WARM_UP_MS = 1000L

        /** The parts that have to be there before a jump lands, and how long it waits. */
        private const val MARGIN_MS = 150L
        private const val PATIENCE_MS = 1500L
        private const val PROBE_STEP = 16

        /** Frames compared to find the same place in both decodes, and tries before giving up. */
        private const val SAMPLE = 8192
        private const val MISSES = 4

        /** Frames a change of level takes. */
        private const val SLOPE = 1024
        private const val CEILING = 0.985f

        /** Parts can be louder than the song: 16 bits hold twice full scale. */
        private const val TO_SHORT = 16384f
        private const val FROM_SHORT = 1 / TO_SHORT
        private val WHOLE = PartLevels().gains()
    }
}

/** The linear PCM a decoder can hand to the output. */
internal enum class PcmEncoding(val bytes: Int) {
    PCM_16(2), PCM_24(3), PCM_32(4), FLOAT(4);

    /** Reads [count] samples from the position of [input], which stays where it is. */
    fun read(input: ByteBuffer, into: FloatArray, count: Int) {
        var at = input.position()
        when (this) {
            PCM_16 -> for (index in 0 until count) {
                into[index] = input.getShort(at) / 32768f
                at += 2
            }
            PCM_24 -> for (index in 0 until count) {
                val value = (input.get(at).toInt() and 0xFF) or
                    ((input.get(at + 1).toInt() and 0xFF) shl 8) or (input.get(at + 2).toInt() shl 16)
                into[index] = value / 8388608f
                at += 3
            }
            PCM_32 -> for (index in 0 until count) {
                into[index] = input.getInt(at) / 2147483648f
                at += 4
            }
            FLOAT -> for (index in 0 until count) {
                val value = input.getFloat(at)
                into[index] = if (value.isFinite()) value else 0f
                at += 4
            }
        }
    }

    fun write(samples: FloatArray, output: ByteBuffer, count: Int) {
        when (this) {
            PCM_16 -> for (index in 0 until count) {
                output.putShort((samples[index] * 32768f).roundToInt().coerceIn(-32768, 32767).toShort())
            }
            PCM_24 -> for (index in 0 until count) {
                val value = (samples[index] * 8388608f).roundToInt().coerceIn(-8388608, 8388607)
                output.put(value.toByte())
                output.put((value shr 8).toByte())
                output.put((value shr 16).toByte())
            }
            // The conversion of a float saturates.
            PCM_32 -> for (index in 0 until count) output.putInt((samples[index] * 2147483648f).toInt())
            FLOAT -> for (index in 0 until count) output.putFloat(samples[index])
        }
    }
}
