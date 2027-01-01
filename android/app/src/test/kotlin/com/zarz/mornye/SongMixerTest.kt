package com.zarz.mornye

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Random
import java.util.concurrent.CancellationException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SongMixerTest {
    private val rate = 8_000
    private val mixers = mutableListOf<SongMixer>()

    /** Moved by hand in tests of how long things take, else the real one. */
    @Volatile private var time = -1L

    /** What an engine that waits has seen of [time]. */
    @Volatile private var seen = Long.MAX_VALUE
    @Volatile private var playing = false
    private val lag = PartsLag()

    @After
    fun close() = mixers.forEach { it.close() }

    /** Noise per part, so every place of the song is unlike any other. */
    private inner class Song(seconds: Int, level: Float = 0.1f) {
        val frames = seconds * rate
        val parts = Array(4) { part -> Random(part.toLong()).let { random -> FloatArray(frames) { (random.nextFloat() * 2 - 1) * level } } }

        fun at(place: Int) = parts.fold(0f) { sum, part -> sum + part[place] }
    }

    /** [lag] frames are told too early, as in a file whose times are estimates. */
    private inner class Source(
        val song: Song,
        val lag: Int = 0,
        val channels: Int = 1,
        override val exact: Boolean = true,
        val delayMs: Long = 0,
        val broken: Boolean = false,

        /** What the engine hands out at once. */
        val piece: Int = 8_000,

        /** How long a piece takes without hurry. */
        val calmMs: Long = delayMs,

        /** Reading lands this many times as far as asked for, as with a wrong bit rate. */
        val stretch: Int = 1,
    ) : SongMixerSource, Exactness {
        val reads = CopyOnWriteArrayList<Long>()
        var engines = 0

        /** Pieces made without hurry. */
        @Volatile var calm = 0

        override fun read(fromMs: Long, neededMs: Long): PartsReader {
            reads.add(fromMs)
            if (broken) throw IllegalStateException("broken")
            val told = (fromMs * rate / 1000).toInt()
            return Reader(this, told * stretch, told * (stretch - 1))
        }

        override fun engine(model: String, sampleRate: Int): SongPartsEngine {
            engines++
            return Engine(this)
        }
    }

    private interface Exactness {
        val exact: Boolean
    }

    private inner class Reader(val source: Source, var place: Int, val early: Int) : PartsReader {
        @Volatile var closed = false
        override val sampleRate = rate
        override val channels = source.channels
        override val exact = source.exact

        override fun next(): SongBlock? {
            if (closed) throw CancellationException()
            val count = min(512, source.song.frames - place)
            if (count <= 0) return null
            val block = SongBlock(512)
            block.place = (place - source.lag - early).toLong()
            block.frames = count
            repeat(count) {
                val value = source.song.at(place++)
                block.data.putFloat(value).putFloat(value)
            }
            return block
        }

        override fun recycle(block: SongBlock) = Unit
        override fun pause(paused: Boolean) = Unit
        override fun close() {
            closed = true
        }
    }

    /** Knows the parts by looking the song up. */
    private inner class Engine(val source: Source) : SongPartsEngine {
        private val heard = ArrayList<Float>()
        private var given = 0
        private var ended = false
        private var origin = -1
        @Volatile private var stopped = false

        override fun push(frames: ByteArray) {
            val data = ByteBuffer.wrap(frames).order(ByteOrder.LITTLE_ENDIAN)
            for (index in 0 until frames.size / 8) heard.add(data.getFloat(index * 8))
            if (origin < 0) origin = (0 until source.song.frames).first { place ->
                (0 until 8).all { source.song.at(place + it) == heard[it] }
            }
        }

        override fun end() {
            ended = true
        }

        override val fed get() = ended || heard.size - given >= source.piece

        override fun next(hurry: Boolean): ByteArray? {
            val delay = if (hurry) source.delayMs else source.calmMs
            if (!hurry) source.calm++
            if (time < 0) {
                if (delay > 0) Thread.sleep(delay)
            } else {
                val done = time + delay
                while (!stopped) {
                    seen = time
                    if (seen >= done) break
                    Thread.sleep(0, 100_000)
                }
                seen = Long.MAX_VALUE
            }
            if (stopped) return null
            val count = min(source.piece, heard.size - given)
            val data = ByteBuffer.allocate(count * 24).order(ByteOrder.LITTLE_ENDIAN)
            repeat(count) {
                for (part in 0 until 3) {
                    val value = source.song.parts[part][origin + given]
                    data.putFloat(value).putFloat(value)
                }
                given++
            }
            return data.array()
        }

        override fun stop() {
            stopped = true
        }

        override fun close() = stop()
    }

    private fun mixer(source: SongMixerSource, startMs: Long = 0) = SongMixer(
        source,
        startMs,
        now = { if (time < 0) System.nanoTime() / 1_000_000 else time },
        lag = lag,
        playing = { playing },
    ).also(mixers::add)

    /**
     * Plays [song] by the clock of the test, 20 ms at a time, from [from] to
     * [to] seconds. Tells per block whether the voice was gone.
     * The mixer is told places [early] seconds before the real ones.
     */
    private fun SongMixer.listen(
        song: Song, from: Double, to: Double, jumped: Boolean = false, early: Double = 0.0,
    ): List<Boolean> {
        val step = rate / 50
        var place = (from * rate).toInt()
        var lands = jumped
        val gone = mutableListOf<Boolean>()
        while (place < to * rate) {
            time += 20
            letWorkersCatchUp()
            val told = place - (early * rate).toInt()
            if (!admits(told.toLong(), rate, 1, lands)) continue
            val heard = play(song, place, step, told, jumped = lands)
            gone.add(
                heard != null && (step - 8 until step).all {
                    abs(heard[it] - (song.at(place + it) - song.parts[2][place + it])) < 1e-3f
                },
            )
            lands = false
            place += step
        }
        return gone
    }

    private fun seconds(blocks: Int) = blocks / 50.0

    private fun order(
        vocals: Double = 1.0, drums: Double = 1.0, bass: Double = 1.0, other: Double = 1.0,
        armed: Boolean = false, model: String? = "model",
    ) = PartsOrder(PartLevels(vocals, drums, bass, other), armed, model)

    /** Keeps the clock of the test still while a busy computer holds up a worker. */
    private fun letWorkersCatchUp() {
        Thread.sleep(1)
        val threads = arrayOfNulls<Thread>(Thread.activeCount() + 8)
        val workers = threads.take(Thread.enumerate(threads))
            .filter { it?.name == "Mornye song parts" }
        val end = System.nanoTime() + 2_000_000_000
        while (System.nanoTime() < end &&
            (seen < time || workers.any { it?.state == Thread.State.RUNNABLE })
        ) Thread.sleep(0, 100_000)
    }

    private fun SongMixer.awaitState(state: SongMixer.State) {
        val limit = System.nanoTime() + 5_000_000_000
        while (this.state != state && System.nanoTime() < limit) Thread.sleep(5)
        assertEquals(state, this.state)
    }

    /** The song is through and the worker sleeps: levels set now reach the next block. */
    private fun SongMixer.awaitRest() {
        val limit = System.nanoTime() + 5_000_000_000
        while (!idle && System.nanoTime() < limit) Thread.sleep(5)
        assertTrue(idle)
        Thread.sleep(20)
    }

    private fun buffer(values: FloatArray, channels: Int = 1): ByteBuffer {
        val buffer = ByteBuffer.allocateDirect(values.size * channels * 4).order(ByteOrder.nativeOrder())
        for (value in values) repeat(channels) { buffer.putFloat(value) }
        buffer.flip()
        return buffer
    }

    /** What is heard of [song] from [from] on, null while it plays untouched. */
    private fun SongMixer.play(
        song: Song, from: Int, frames: Int, told: Int = from, jumped: Boolean = false, channels: Int = 1,
    ): FloatArray? {
        val input = buffer(FloatArray(frames) { song.at(from + it) }, channels)
        val output = ByteBuffer.allocateDirect(input.capacity()).order(ByteOrder.nativeOrder())
        val mixed = mix(input, output, PcmEncoding.FLOAT, told.toLong(), rate, channels, jumped)
        assertEquals("the input stays where it is", 0, input.position())
        if (!mixed) {
            assertEquals(0, output.position())
            return null
        }
        output.flip()
        return FloatArray(frames) { output.getFloat(it * channels * 4) }
    }

    private fun assertClose(expected: (Int) -> Float, actual: FloatArray?, from: Int = 0) {
        requireNotNull(actual)
        for (index in from until actual.size) assertEquals("frame $index", expected(index), actual[index], 1e-3f)
    }

    @Test
    fun levelsBecomeGainsInTheOrderOfTheEngine() {
        assertArrayEquals(
            floatArrayOf(1f, 0f, PartLevels.gain(0.5), 1f),
            PartLevels(vocals = 0.5, bass = 0.0).gains(),
            1e-6f,
        )
        assertEquals(0.3536f, PartLevels.gain(0.5), 1e-3f)
        assertEquals(1f, PartLevels.gain(Double.NaN), 0f)
        assertFalse(PartLevels().changesSong)
    }

    @Test
    fun anOrderWithoutAModelAsksForNothing() {
        val values = mapOf("vocals" to 0.0, "drums" to 1, "armed" to true, "model" to null)
        assertEquals(order(vocals = 0.0, armed = true, model = null), PartsOrder.parse(values::get))
        assertFalse(PartsOrder.parse(values::get).wanted)
        assertTrue(order(armed = true).wanted)
        assertTrue(order(vocals = 0.0).wanted)
        assertFalse(order().wanted)
    }

    @Test
    fun nothingAskedForLeavesTheSongAlone() {
        val song = Song(4)
        val source = Source(song)
        val mixer = mixer(source)
        mixer.set(order())
        assertNull(mixer.play(song, 0, 800, jumped = true))
        assertEquals(SongMixer.State.OFF, mixer.state)
        assertTrue(source.reads.isEmpty())
    }

    @Test
    fun aPartTurnedDownLeavesTheRestAsItWas() {
        val song = Song(6)
        val mixer = mixer(Source(song))
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        val heard = mixer.play(song, 0, 2_000, jumped = true)
        assertClose({ song.at(it) - song.parts[2][it] }, heard)
    }

    @Test
    fun onlyAPartIsLeftWhenTheOthersAreTurnedDown() {
        val song = Song(6)
        val mixer = mixer(Source(song, channels = 2))
        mixer.set(order(drums = 0.0, bass = 0.0, other = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        val heard = mixer.play(song, 0, 2_000, jumped = true, channels = 2)
        assertClose({ song.parts[2][it] }, heard)
    }

    @Test
    fun levelsMoveWithoutAStep() {
        val song = Song(6)
        val mixer = mixer(Source(song))
        mixer.set(order(armed = true))
        mixer.awaitState(SongMixer.State.READY)
        mixer.awaitRest()
        assertNull(mixer.play(song, 0, 2_000, jumped = true))
        mixer.set(order(drums = 0.0))
        Thread.sleep(20)
        val heard = requireNotNull(mixer.play(song, 2_000, 2_000))
        assertEquals(song.at(2_000), heard[0], 1e-3f)
        assertClose({ song.at(2_000 + it) - song.parts[0][2_000 + it] }, heard, 1_024)
        // And back to the untouched song.
        mixer.set(order(armed = true))
        Thread.sleep(20)
        requireNotNull(mixer.play(song, 4_000, 2_000))
        assertNull(mixer.play(song, 6_000, 2_000))
    }

    @Test
    fun theSongEndsWithItsParts() {
        val song = Song(3)
        val mixer = mixer(Source(song))
        mixer.set(order(bass = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        mixer.awaitRest()
        val from = song.frames - 1_000
        assertClose({ song.at(from + it) - song.parts[1][from + it] }, mixer.play(song, from, 1_000, jumped = true))
    }

    @Test
    fun aLongSongIsTakenApartInRings() {
        val song = Song(60)
        val mixer = mixer(Source(song))
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        var place = 0
        while (place < song.frames - rate) {
            mixer.awaitState(SongMixer.State.READY)
            val from = place
            assertClose(
                { song.at(from + it) - song.parts[2][from + it] },
                mixer.play(song, from, 2_000, jumped = from == 0),
            )
            place += 2_000
        }
    }

    @Test
    fun aJumpWaitsForThePartsOnlyWhileTheyAreNeeded() {
        val song = Song(40)
        val source = Source(song, delayMs = 150)
        val mixer = mixer(source)
        mixer.set(order(armed = true))
        assertTrue(mixer.admits(0, rate, 1, true))
        mixer.set(order(vocals = 0.0))
        assertTrue("a gapless transition never waits", mixer.admits(0, rate, 1, false))
        mixer.awaitState(SongMixer.State.READY)
        assertTrue(mixer.admits(0, rate, 1, true))
        assertFalse(mixer.admits(30L * rate, rate, 1, true))
        mixer.awaitState(SongMixer.State.READY)
        assertTrue(mixer.admits(30L * rate, rate, 1, true))
        assertEquals("decoding starts early", 29_000L, source.reads.last())
    }

    @Test
    fun aJumpDoesNotWaitForever() {
        time = 0
        val mixer = mixer(Source(Song(20), delayMs = 9_000))
        mixer.set(order(vocals = 0.0))
        Thread.sleep(50)
        assertFalse(mixer.admits(0, rate, 1, true))
        time = 1_499
        assertFalse(mixer.admits(0, rate, 1, true))
        time = 1_501
        assertTrue(mixer.admits(0, rate, 1, true))
    }

    @Test
    fun anEngineOfSecondsIsReadyAfterItsFirstPiece() {
        time = 0
        val song = Song(50)
        val source = Source(song, delayMs = 3_000, piece = 34 * rate / 5)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        playing = true
        val gone = mixer.listen(song, 0.0, 40.0, jumped = true)
        // It waited for 1.5 s, and the parts came 3 s after they were asked for.
        assertEquals(1.5, seconds(gone.indexOf(true)), 0.5)
        assertFalse("no hole afterwards", false in gone.drop(gone.indexOf(true)))
        assertEquals("one run", listOf(0L), source.reads.toList())
        assertEquals(3.0, lag.seconds, 0.5)
    }

    @Test
    fun aSongThatPlaysIsTakenApartFromAheadOfIt() {
        time = 0
        lag.seconds = 4.0
        playing = true
        val song = Song(60)
        val source = Source(song, delayMs = 4_000, piece = 34 * rate / 5)
        val mixer = mixer(source, startMs = 10_000)
        mixer.set(order(vocals = 0.0))
        val gone = mixer.listen(song, 10.0, 50.0, jumped = true)
        assertEquals(4.0, seconds(gone.indexOf(true)), 0.5)
        assertFalse("no hole afterwards", false in gone.drop(gone.indexOf(true)))
        assertEquals(listOf(12_600L), source.reads.toList())
    }

    @Test
    fun aLateEngineIsNotWaitedForAfterAJump() {
        time = 0
        lag.seconds = 3.0
        playing = true
        val song = Song(60)
        val source = Source(song, delayMs = 3_000, piece = 34 * rate / 5)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        assertTrue(mixer.admits(0, rate, 1, true))
        mixer.listen(song, 0.0, 5.0)
        mixer.sought(40_000)
        assertTrue(mixer.admits(40L * rate, rate, 1, true))
        mixer.listen(song, 40.0, 40.2)
        // Another jump to where the run on its way is still of use.
        mixer.sought(41_000)
        assertTrue(mixer.admits(41L * rate, rate, 1, true))
        val gone = mixer.listen(song, 41.0, 50.0)
        assertTrue(true in gone)
        assertEquals(2, source.reads.size)
        assertEquals(41.7, source.reads.last() / 1000.0, 0.3)
    }

    @Test
    fun onePieceIsNoVerdict() {
        time = 0
        playing = true
        val song = Song(60)
        val mixer = mixer(Source(song, delayMs = 6_500, piece = 34 * rate / 5))
        mixer.set(order(vocals = 0.0))
        mixer.listen(song, 0.0, 10.0)
        assertTrue(mixer.state != SongMixer.State.SLOW)
        mixer.listen(song, 10.0, 25.0)
        assertEquals(SongMixer.State.SLOW, mixer.state)
    }

    @Test
    fun anEngineThatNeverCatchesUpIsSlow() {
        time = 0
        playing = true
        val song = Song(100)
        val source = Source(song, delayMs = 14_000, piece = 34 * rate / 5)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        mixer.listen(song, 0.0, 60.0)
        assertEquals(SongMixer.State.SLOW, mixer.state)
        assertTrue("runs: ${source.reads}", source.reads.size <= 3)
    }

    @Test
    fun theShortEndOfASongIsNoVerdict() {
        time = 0
        playing = true
        val song = Song(30)
        val mixer = mixer(Source(song, delayMs = 2_500, piece = 34 * rate / 5), startMs = 28_000)
        mixer.set(order(vocals = 0.0))
        repeat(4) {
            mixer.sought(28_000)
            mixer.listen(song, 28.0, 30.0, jumped = true)
        }
        assertTrue(mixer.state != SongMixer.State.SLOW)
    }

    @Test
    fun aCalmPaceThatIsTooSlowIsLeft() {
        time = 0
        playing = true
        val song = Song(120)
        val source = Source(song, delayMs = 2_500, calmMs = 9_000, piece = 34 * rate / 5)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        val gone = mixer.listen(song, 0.0, 100.0)
        assertFalse("no hole afterwards", false in gone.drop(gone.indexOf(true)))
        assertEquals("tried once", 1, source.calm)
    }

    @Test
    fun aCalmPaceThatIsFastEnoughStays() {
        time = 0
        playing = true
        val song = Song(80)
        val source = Source(song, delayMs = 2_000, calmMs = 3_000, piece = 34 * rate / 5)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        val gone = mixer.listen(song, 0.0, 60.0)
        assertFalse("no hole afterwards", false in gone.drop(gone.indexOf(true)))
        assertTrue("calm pieces: ${source.calm}", source.calm >= 5)
    }

    @Test
    fun aSecondDecodeWithOtherTimesIsFoundAgain() {
        val song = Song(12)
        val mixer = mixer(Source(song, lag = 700, exact = false))
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        // The voice is never put on top of a song it does not belong to.
        val first = requireNotNull(mixer.play(song, 1_000, 8_192, jumped = true))
        assertClose({ song.at(1_000 + it) }, first)
        mixer.awaitState(SongMixer.State.READY)
        var heard: FloatArray? = null
        var place = 1_000 + 8_192
        repeat(4) {
            heard = mixer.play(song, place, 2_000)
            place += 2_000
            Thread.sleep(100)
        }
        val from = place - 2_000
        assertClose({ song.at(from + it) - song.parts[2][from + it] }, heard)
    }

    /** Times in such a file count from where reading began: the worker begins there too. */
    @Test
    fun estimatedTimesAreCountedFromTheSamePlace() {
        time = 0
        lag.seconds = 3.0
        playing = true
        val song = Song(100)
        val source = Source(song, exact = false, delayMs = 2_000, piece = 34 * rate / 5, stretch = 2)
        val mixer = mixer(source)
        mixer.readFrom(0)
        mixer.set(order(vocals = 0.0))
        assertTrue(mixer.listen(song, 0.0, 10.0).last())
        mixer.sought(30_000)
        // It is told once the player reads there, maybe after the first sound.
        val gone = mixer.listen(song, 60.0, 61.0, jumped = true, early = 30.0) +
            run { mixer.readFrom(30_000); mixer.listen(song, 61.0, 90.0, early = 30.0) }
        assertEquals(3.0, seconds(gone.indexOf(true)), 1.5)
        assertFalse("no hole afterwards", false in gone.drop(gone.indexOf(true)))
        // A jump within what the player has read already changes no clock.
        mixer.sought(35_000)
        val again = mixer.listen(song, 65.0, 75.0, jumped = true, early = 30.0)
        assertTrue(again.last())
        assertEquals(30_000L, source.reads.last())
    }

    @Test
    fun anotherRecordingIsLeftAlone() {
        val song = Song(40)
        val other = object : SongMixerSource {
            val foreign = Source(Song(40, level = 0.2f), exact = true)
            override fun read(fromMs: Long, neededMs: Long) = foreign.read(fromMs, neededMs)
            override fun engine(model: String, sampleRate: Int) = foreign.engine(model, sampleRate)
        }
        // The same noise at twice the level is not the same sound.
        val mixer = mixer(other)
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        var place = 0
        while (mixer.state != SongMixer.State.UNAVAILABLE && place < 30 * rate) {
            val from = place
            assertClose({ song.at(from + it) }, mixer.play(song, from, 8_192, jumped = from == 0))
            place += 8_192
            Thread.sleep(100)
        }
        assertEquals(SongMixer.State.UNAVAILABLE, mixer.state)
        assertNull(mixer.play(song, place, 800, jumped = true))
    }

    @Test
    fun aSongThatCannotBeReadIsUnavailable() {
        val source = Source(Song(4), broken = true)
        val mixer = mixer(source)
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.UNAVAILABLE)
        assertEquals(3, source.reads.size)
        assertTrue(mixer.admits(0, rate, 1, true))
        assertNull(mixer.play(source.song, 0, 800, jumped = true))
    }

    @Test
    fun loudPartsStayBelowFullScale() {
        val song = Song(4, level = 0.9f)
        val mixer = mixer(Source(song))
        mixer.set(order(vocals = 0.0))
        mixer.awaitState(SongMixer.State.READY)
        val heard = requireNotNull(mixer.play(song, 0, 4_000, jumped = true))
        assertTrue(heard.maxOf { abs(it) } <= 1f)
        assertTrue(heard.drop(64).maxOf { abs(it) } <= 0.986f)
    }

    @Test
    fun loudnessFollowsThePlaceHeard() {
        val song = Song(4)
        for (place in rate until song.frames) song.parts[2][place] = 0f
        val mixer = mixer(Source(song))
        mixer.set(order(armed = true))
        mixer.awaitState(SongMixer.State.READY)
        mixer.awaitRest()
        assertEquals(0.058f, mixer.loudness(500)[2], 0.02f)
        assertEquals(0f, mixer.loudness(2_000)[2], 1e-4f)
        assertEquals(0.058f, mixer.loudness(2_000)[3], 0.02f)
        assertEquals(0f, mixer.loudness(60_000)[3], 0f)
    }

    @Test
    fun everyEncodingComesBackAsItWas() {
        val samples = floatArrayOf(0f, 0.5f, -0.5f, 0.999f, -1f)
        for (encoding in PcmEncoding.entries) {
            val buffer = ByteBuffer.allocate(samples.size * encoding.bytes).order(ByteOrder.nativeOrder())
            encoding.write(samples, buffer, samples.size)
            buffer.flip()
            val read = FloatArray(samples.size)
            encoding.read(buffer, read, samples.size)
            assertEquals(0, buffer.position())
            assertArrayEquals(encoding.name, samples, read, 1e-4f)
        }
    }

    @Test
    fun placesAreCountedRatherThanTold() {
        val clock = SongClock()
        assertEquals(44_100, clock.locate(1_000_000, 44_100))
        assertTrue(clock.jumped)
        clock.played(44_100, 1_152)
        assertEquals(45_252, clock.locate(1_026_000, 44_100))
        assertFalse(clock.jumped)
        assertEquals(max(0, 88_200), clock.locate(2_000_000, 44_100).toInt())
    }

    @Test
    fun onlyTimesFromAnIndexAreExact() {
        assertFalse(Media3SongReader.exactTimes("audio/mpeg", "audio/mpeg"))
        assertFalse(Media3SongReader.exactTimes("audio/mp4a-latm", "audio/mp4a-latm"))
        assertTrue(Media3SongReader.exactTimes("audio/mp4", "audio/mp4a-latm"))
        assertTrue(Media3SongReader.exactTimes("audio/flac", "audio/flac"))
    }
}
