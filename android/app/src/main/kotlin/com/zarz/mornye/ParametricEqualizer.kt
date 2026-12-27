package com.zarz.mornye

import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sqrt
import xyz.luan.audioplayers.player.EqualizerSettings

/** One filter of the `setEqualizer` configuration's `filters`. */
internal data class ParametricFilter(
    val type: String,
    val frequency: Double,
    val gain: Double,
    val q: Double,
) {
    /**
     * `b0, b1, b2, a1, a2` of the cookbook section
     * (https://www.w3.org/TR/audio-eq-cookbook/), the same on every platform.
     */
    fun coefficients(rate: Double): DoubleArray {
        val out = DoubleArray(5)
        writeCoefficients(rate, out, 0)
        return out
    }

    /** Writes `b0, b1, b2, a1, a2` into [out] starting at [offset] with zero allocations. */
    fun writeCoefficients(rate: Double, out: DoubleArray, offset: Int) {
        val w = 2 * PI * min(frequency, rate * 0.45) / rate
        val a = 10.0.pow(gain / 40)
        val cosine = cos(w)
        val alpha = sin(w) / (2 * q)
        val slope = 2 * sqrt(a) * alpha
        val b0: Double
        val b1: Double
        val b2: Double
        val a0: Double
        val a1: Double
        val a2: Double
        when (type) {
            LOW_SHELF -> {
                b0 = a * ((a + 1) - (a - 1) * cosine + slope)
                b1 = 2 * a * ((a - 1) - (a + 1) * cosine)
                b2 = a * ((a + 1) - (a - 1) * cosine - slope)
                a0 = (a + 1) + (a - 1) * cosine + slope
                a1 = -2 * ((a - 1) + (a + 1) * cosine)
                a2 = (a + 1) + (a - 1) * cosine - slope
            }
            HIGH_SHELF -> {
                b0 = a * ((a + 1) + (a - 1) * cosine + slope)
                b1 = -2 * a * ((a - 1) + (a + 1) * cosine)
                b2 = a * ((a + 1) + (a - 1) * cosine - slope)
                a0 = (a + 1) - (a - 1) * cosine + slope
                a1 = 2 * ((a - 1) - (a + 1) * cosine)
                a2 = (a + 1) - (a - 1) * cosine - slope
            }
            else -> {
                b0 = 1 + alpha * a
                b1 = -2 * cosine
                b2 = 1 - alpha * a
                a0 = 1 + alpha / a
                a1 = -2 * cosine
                a2 = 1 - alpha / a
            }
        }
        val invA0 = 1.0 / a0
        out[offset] = b0 * invA0
        out[offset + 1] = b1 * invA0
        out[offset + 2] = b2 * invA0
        out[offset + 3] = a1 * invA0
        out[offset + 4] = a2 * invA0
    }

    companion object {
        const val PEAK = "peak"
        const val LOW_SHELF = "lowshelf"
        const val HIGH_SHELF = "highshelf"
        /** The listener's own filters and the headphones' correction. */
        const val MAX_FILTERS = 32

        /**
         * The filters of a configuration, or null when it is off or plays
         * the graphic bands alone.
         */
        fun parse(data: Map<String, Any?>): List<ParametricFilter>? {
            if (data["enabled"] != true) return null
            val raw = data["filters"] as? List<*> ?: return null
            require(raw.size <= MAX_FILTERS) { "Too many equalizer filters" }
            return raw.map { entry ->
                val filter = entry as? Map<*, *> ?: error("Invalid equalizer filter")
                fun number(key: String): Double =
                    (filter[key] as? Number)?.toDouble()?.takeIf { it.isFinite() }
                        ?: error("Invalid equalizer filter")
                val type = filter["type"] as? String
                require(type == PEAK || type == LOW_SHELF || type == HIGH_SHELF) { "Unknown equalizer filter" }
                ParametricFilter(
                    type = type!!,
                    frequency = number("frequency").also { require(it in 10.0..24000.0) },
                    gain = number("gain").also { require(abs(it) <= 24) },
                    q = number("q").also { require(it in 0.05..40.0) },
                )
            }
        }
    }
}

/**
 * The parametric equalizer's own DSP on decoded PCM: input gain, then the
 * filters. The platform equalizer is a bank of fixed bands and cannot hold
 * a filter with its own frequency and width.
 *
 * The player thread publishes a plan. The playback thread owns the filter state.
 */
internal class ParametricEqualizerDsp {
    private class Plan(val inputGain: Double, val filters: List<ParametricFilter>, val peaksOnly: Boolean = false)

    @Volatile
    private var plan: Plan? = null

    /** The plan the sections were built for; playback thread only. */
    private var built: Plan? = null
    private var rate = 0.0
    private var channels = 0

    // Per section and channel: coefficients, their targets and the state.
    private var sections = 0
    private var coefficients = DoubleArray(0)
    private var targets = DoubleArray(0)
    private var state = DoubleArray(0)
    private var ramp = 0
    private var gain = 1.0
    private var targetGain = 1.0
    private var noise = 0x2545F491
    private var peakGain = 1.0
    private var peakRelease = 0.0
    private var frameSamples = DoubleArray(0)

    val active: Boolean get() = plan != null

    /** Prepare decoded PCM first. Return only the work left for the session effect. */
    fun configure(data: Map<String, Any?>): EqualizerSettings? {
        val settings = EqualizerSettings.parse(data) ?: run {
            disable()
            return null
        }
        val filters = ParametricFilter.parse(data)
        val boost = (data["boostGain"] as? Number)?.toDouble() ?: 0.0
        require(boost.isFinite() && boost >= 0)
        // Even flat bands can change the output level when Android inserts
        // DynamicsProcessing. Leave that path alone at unity, preserving the
        // optional peak ceiling on the PCM we already have.
        if (boost == 0.0 && settings.flat && filters.orEmpty().none { it.gain != 0.0 }) {
            if (!settings.limiter) {
                disable()
            } else if (plan?.peaksOnly != true) {
                plan = Plan(1.0, emptyList(), peaksOnly = true)
            }
            return null
        }
        // Put the filters' input gain ahead of them. A normalization boost
        // stays at the platform limiter so integer PCM does not clip first.
        plan = filters?.let {
            val inputGain = (settings.inputGain - boost).coerceIn(-48.0, 12.0)
            Plan(10.0.pow(inputGain / 20), it)
        }
        return if (filters == null) settings else settings.copy(inputGain = boost.coerceAtMost(12.0).toFloat())
    }

    fun disable() {
        plan = null
    }

    /** Losing the session limiter must not also remove a cut from decoded PCM. */
    fun sessionFailed() {
        val current = plan
        plan = if (current != null && current.inputGain < 1.0) Plan(current.inputGain, emptyList()) else null
    }

    fun prepare(sampleRate: Int, channelCount: Int) {
        rate = sampleRate.toDouble()
        channels = channelCount
        peakRelease = if (rate > 0) 1.0 - exp(-1.0 / (rate * 0.060)) else 0.0
        built = null
    }

    /** A seek breaks continuity. Start with the current preset, even mid-ramp. */
    fun reset() {
        built = null
        peakGain = 1.0
    }

    private fun build(next: Plan) {
        if (next.peaksOnly) {
            peakGain = 1.0
            if (frameSamples.size != channels) frameSamples = DoubleArray(channels)
            built = next
            return
        }
        val smooth = built?.peaksOnly == false && next.filters.size == sections
        if (!smooth) {
            sections = next.filters.size
            if (coefficients.size != sections * 5) {
                coefficients = DoubleArray(sections * 5)
                targets = DoubleArray(sections * 5)
            }
            val size = sections * channels * 2
            if (state.size == size) state.fill(0.0) else state = DoubleArray(size)
        }
        for (index in next.filters.indices) {
            next.filters[index].writeCoefficients(rate, targets, index * 5)
        }
        targetGain = next.inputGain
        if (smooth) {
            // A change slides over 5 ms, so a slider does not click.
            ramp = max(1, (rate * 0.005).toInt())
        } else {
            targets.copyInto(coefficients)
            gain = targetGain
            ramp = 0
        }
        built = next
    }

    private fun advanceRamp() {
        val step = 1.0 / ramp
        val coeffs = coefficients
        val dest = targets
        for (index in coeffs.indices) {
            coeffs[index] += (dest[index] - coeffs[index]) * step
        }
        gain += (targetGain - gain) * step
        ramp--
    }

    private fun filterSample(raw: Double, channel: Int): Double {
        var value = if (raw.isFinite()) raw * gain else 0.0
        val coeffs = coefficients
        val zState = state
        val channelCount = channels
        val sectionCount = sections
        for (section in 0 until sectionCount) {
            val c = section * 5
            val z = (section * channelCount + channel) * 2
            val out = coeffs[c] * value + zState[z]
            zState[z] = coeffs[c + 1] * value - coeffs[c + 3] * out + zState[z + 1]
            zState[z + 1] = coeffs[c + 2] * value - coeffs[c + 4] * out
            value = out
        }
        if (!value.isFinite()) {
            // A filter that ran away starts over in silence.
            zState.fill(0.0)
            return 0.0
        }
        return value
    }

    /**
     * Flat with just the limiter: one gain for all channels, instant attack
     * and a 60 ms release, like the Darwin player. No gain change or dither
     * below the ceiling unless recovering from a peak.
     */
    private inline fun limitPeaks(frames: Int, scale: Double, read: () -> Double, write: (Double) -> Unit) {
        val ceiling = scale * PEAK_CEILING
        val samples = frameSamples
        var level = peakGain
        repeat(frames) {
            var peak = 0.0
            for (channel in samples.indices) {
                val raw = read()
                val value = if (raw.isFinite()) raw else 0.0
                samples[channel] = value
                peak = max(peak, abs(value))
            }
            val wanted = if (peak > ceiling) ceiling / peak else 1.0
            if (wanted < level) {
                level = wanted
            } else if (level < 1.0) {
                level += (wanted - level) * peakRelease
                if (wanted == 1.0 && level > 0.9999999) level = 1.0
            }
            for (sample in samples) write(sample * level)
        }
        peakGain = level
    }

    /**
     * Writes the processed frames of [input] to [output], which has room
     * for them. Returns false, with nothing read, when the equalizer is off
     * or cannot read [encoding].
     */
    fun process(input: ByteBuffer, output: ByteBuffer, encoding: Int): Boolean {
        val current = plan ?: return false
        val width = when (encoding) {
            C.ENCODING_PCM_16BIT -> 2
            C.ENCODING_PCM_24BIT -> 3
            C.ENCODING_PCM_32BIT, C.ENCODING_PCM_FLOAT -> 4
            else -> return false
        }
        if (channels <= 0 || rate <= 0) return false
        if (input.remaining() % (width * channels) != 0) return false
        if (current !== built) build(current)
        val channelCount = channels
        val frames = input.remaining() / (width * channelCount)
        if (current.peaksOnly) {
            when (encoding) {
                C.ENCODING_PCM_16BIT -> limitPeaks(frames, 32768.0, { input.short.toDouble() }) {
                    output.putShort(it.roundToLong().toShort())
                }
                C.ENCODING_PCM_FLOAT -> limitPeaks(frames, 1.0, { input.float.toDouble() }) {
                    output.putFloat(it.toFloat())
                }
                C.ENCODING_PCM_24BIT -> limitPeaks(frames, 8388608.0, {
                    ((input.get().toInt() and 0xFF) or ((input.get().toInt() and 0xFF) shl 8) or
                        (input.get().toInt() shl 16)).toDouble()
                }) {
                    val sample = it.roundToLong().toInt()
                    output.put(sample.toByte())
                    output.put((sample shr 8).toByte())
                    output.put((sample shr 16).toByte())
                }
                else -> limitPeaks(frames, 2147483648.0, { input.int.toDouble() }) {
                    output.putInt(it.roundToLong().toInt())
                }
            }
            return true
        }
        var position = input.position()
        when (encoding) {
            C.ENCODING_PCM_16BIT -> {
                for (frame in 0 until frames) {
                    if (ramp > 0) advanceRamp()
                    for (channel in 0 until channelCount) {
                        val value = filterSample(input.getShort(position) / 32768.0, channel)
                        // Triangular dither of one step hides the rounding.
                        val dithered = value * 32768.0 + random() - random()
                        output.putShort(dithered.roundToLong().coerceIn(-32768, 32767).toShort())
                        position += 2
                    }
                }
            }
            C.ENCODING_PCM_FLOAT -> {
                for (frame in 0 until frames) {
                    if (ramp > 0) advanceRamp()
                    for (channel in 0 until channelCount) {
                        val value = filterSample(input.getFloat(position).toDouble(), channel)
                        output.putFloat(value.toFloat())
                        position += 4
                    }
                }
            }
            C.ENCODING_PCM_24BIT -> {
                for (frame in 0 until frames) {
                    if (ramp > 0) advanceRamp()
                    for (channel in 0 until channelCount) {
                        val raw = (
                            (input.get(position).toInt() and 0xFF) or
                                ((input.get(position + 1).toInt() and 0xFF) shl 8) or
                                (input.get(position + 2).toInt() shl 16)
                            ) / 8388608.0
                        val value = filterSample(raw, channel)
                        val sample = (value * 8388608.0).roundToLong().coerceIn(-8388608, 8388607).toInt()
                        output.put(sample.toByte())
                        output.put((sample shr 8).toByte())
                        output.put((sample shr 16).toByte())
                        position += 3
                    }
                }
            }
            else -> {
                for (frame in 0 until frames) {
                    if (ramp > 0) advanceRamp()
                    for (channel in 0 until channelCount) {
                        val value = filterSample(input.getInt(position) / 2147483648.0, channel)
                        output.putInt(
                            (value * 2147483648.0).roundToLong().coerceIn(-2147483648L, 2147483647L).toInt(),
                        )
                        position += 4
                    }
                }
            }
        }
        input.position(position)
        return true
    }

    /** Uniform in 0 until 1; an xorshift is enough for dither. */
    private fun random(): Double {
        noise = noise xor (noise shl 13)
        noise = noise xor (noise ushr 17)
        noise = noise xor (noise shl 5)
        return (noise ushr 8) / 16777216.0
    }

    private companion object {
        val PEAK_CEILING = EqualizerSettings.PEAK_CEILING
    }
}

/**
 * MediaCodec lends us a read-only view until it releases or flushes the
 * output. DefaultAudioSink can still drain a partial write at end of stream.
 * Keep those bytes in our own reusable buffer, also used for filtered PCM.
 */
internal class ParametricEqualizerWrite {
    private var source: ByteBuffer? = null
    private var owned = ByteBuffer.allocateDirect(0)

    /** Null when no filters were requested for this block, even if enabled during a retry. */
    var filtered: Boolean? = null
        private set

    fun bufferFor(input: ByteBuffer, dsp: ParametricEqualizerDsp, encoding: Int): ByteBuffer {
        val borrowed = input.isReadOnly
        if (source !== input) {
            val filter = dsp.active && input.hasRemaining()
            filtered = if (borrowed || filter) fillBuffer(input, dsp, encoding, filter) else null
            source = input
        }
        return if (borrowed || filtered == true) owned else input
    }

    private fun fillBuffer(input: ByteBuffer, dsp: ParametricEqualizerDsp, encoding: Int, filter: Boolean): Boolean? {
        if (owned.capacity() < input.remaining()) {
            owned = ByteBuffer.allocateDirect(input.remaining())
        }
        owned.clear()
        owned.order(input.order())
        val start = input.position()
        try {
            val applied = if (filter) dsp.process(input, owned, encoding) else null
            if (applied != true && input.isReadOnly) owned.put(input)
            owned.flip()
            return applied
        } finally {
            // Only the bytes accepted by the real sink count as handled.
            input.position(start)
        }
    }

    inline fun forward(input: ByteBuffer, selected: ByteBuffer, handle: (ByteBuffer) -> Boolean): Boolean {
        var done = false
        try {
            done = handle(selected)
            return done
        } finally {
            // A stalled sink may drop the tail, or throw after a partial write.
            // Mirror its position even then, just as for a passthrough buffer.
            if (selected !== input) input.position(input.limit() - selected.remaining())
            if (done) clear()
        }
    }

    fun clear() {
        source = null
    }
}

/**
 * Runs [dsp] over the PCM on its way into [sink]. It sits in front of the
 * sink, not in its processor chain, which `DefaultAudioSink` skips for the
 * float PCM of high resolution songs.
 *
 * Its changes are heard once the audio already in the track's buffer has
 * played (about a second), unlike the platform equalizer behind it.
 */
@OptIn(UnstableApi::class)
internal class ParametricEqualizerSink(
    sink: AudioSink,
    private val dsp: ParametricEqualizerDsp,
) : ForwardingAudioSink(sink) {
    private var encoding = C.ENCODING_INVALID

    private val write = ParametricEqualizerWrite()

    /** Whether the last buffer went through the filters; logged on change. */
    private var playing: Boolean? = null

    override fun configure(config: AudioSink.AudioSinkConfig) {
        super.configure(config)
        val format = config.format
        encoding = if (format.sampleMimeType == MimeTypes.AUDIO_RAW) format.pcmEncoding else C.ENCODING_INVALID
        dsp.prepare(format.sampleRate, format.channelCount)
        playing = null
    }

    override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
        val output = write.bufferFor(buffer, dsp, encoding)
        val played = write.filtered
        if (played != playing) {
            playing = played
            if (played != null) {
                Log.i(TAG, "Parametric equalizer ${if (played) "plays" else "cannot play"} PCM encoding $encoding")
            }
        }
        return write.forward(buffer, output) { super.handleBuffer(it, presentationTimeUs, encodedAccessUnitCount) }
    }

    override fun flush() {
        write.clear()
        dsp.reset()
        super.flush()
    }

    override fun reset() {
        write.clear()
        dsp.reset()
        super.reset()
    }

    private companion object {
        const val TAG = "ParametricEqualizer"
    }
}
