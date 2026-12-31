package xyz.luan.audioplayers.player

import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.LoudnessEnhancer
import androidx.annotation.RequiresApi
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** One validated configuration for the MediaPlayer and Media3 session effects. */
data class EqualizerSettings(
    val gains: List<Float>,
    val frequencies: List<Float>,
    val inputGain: Float,
    val balance: Float,
    val compressor: Boolean,
    val attack: Float,
    val release: Float,
    val threshold: Float,
    val ratio: Float,
    val limiter: Boolean,
) {
    /** Whether the mixer has no gain or dynamics work apart from the peak ceiling. */
    val flat: Boolean
        get() = inputGain == 0f && balance == 0f && !compressor && gains.all { it == 0f }

    /** Whether all the mixer has to do is play louder without clipping. */
    val raiseOnly: Boolean
        get() = inputGain > 0f && limiter && copy(inputGain = 0f).flat

    /** Cutoff of each pre-EQ band: the geometric middle to the next band. */
    fun cutoffs(): List<Float> = gains.indices.map { index ->
        if (index == gains.lastIndex) 24000f else sqrt(frequencies[index] * frequencies[index + 1])
    }

    /** Input gain per channel, with the balance folded in. */
    fun channelGain(channel: Int): Float {
        val amplitude = when (channel) {
            0 -> if (balance > 0) 1f - balance else 1f
            1 -> if (balance < 0) 1f + balance else 1f
            else -> 1f
        }
        return inputGain + 20f * log10(amplitude.coerceAtLeast(0.000001f))
    }

    companion object {
        const val CEILING_DB = -0.5f
        val PEAK_CEILING = 10.0.pow(CEILING_DB / 20.0)

        /** MediaPlayer only exposes channel volumes, so cap the louder side and preserve the pan. */
        fun volumeScale(left: Float, right: Float): Float {
            val peak = maxOf(left, right)
            return if (peak > PEAK_CEILING) (PEAK_CEILING / peak).toFloat() else 1f
        }

        /** Null when the configuration turns the equalizer off. */
        fun parse(data: Map<String, Any?>): EqualizerSettings? {
            if (data["enabled"] != true) return null
            val gains = (data["gains"] as? List<*>)?.map { (it as Number).toFloat() }
                ?: error("Missing equalizer bands")
            val frequencies = (data["frequencies"] as? List<*>)?.map { (it as Number).toFloat() }
                ?: error("Missing equalizer frequencies")
            require(gains.size in listOf(5, 10, 15, 31) && gains.size == frequencies.size)
            require(gains.all { it.isFinite() && it in -24f..24f })
            require(frequencies.all { it.isFinite() && it > 0f })
            require(frequencies.zipWithNext().all { (left, right) -> left < right })
            fun number(key: String, fallback: Float, min: Float, max: Float): Float =
                ((data[key] as? Number)?.toFloat() ?: fallback).let {
                    require(it.isFinite())
                    it.coerceIn(min, max)
                }
            return EqualizerSettings(
                gains = gains,
                frequencies = frequencies,
                inputGain = number("inputGain", 0f, -48f, 12f),
                balance = number("balance", 0f, -1f, 1f),
                compressor = data["compressor"] == true,
                attack = number("attack", 10f, 1f, 100f),
                release = number("release", 150f, 20f, 1000f),
                threshold = number("threshold", -18f, -60f, 0f),
                ratio = number("ratio", 3f, 1f, 20f),
                limiter = data["limiter"] != false,
            )
        }
    }
}

/**
 * Keep cuts on the player. Android can render audio before its session effect
 * attaches, or while the mixer is being replaced after a seek. Always scale
 * the requested channel volumes, never the result of an earlier fade or cut.
 */
class EqualizerVolume(private val write: (Float, Float) -> Unit) {
    private var left = 1f
    private var right = 1f
    private var attenuation = 1f
    private var limit = false

    fun set(left: Float, right: Float = left) {
        this.left = left
        this.right = right
        val scale = if (limit) minOf(attenuation, EqualizerSettings.volumeScale(left, right)) else attenuation
        write(left * scale, right * scale)
    }

    fun configure(
        settings: EqualizerSettings?,
        pcmFiltered: Boolean = false,
        updateEffect: (EqualizerSettings?) -> Unit,
    ) {
        val gain = settings?.inputGain ?: 0f
        val next = if (gain < 0f) 10.0.pow(gain / 20.0).toFloat() else 1f
        val remaining = if (gain < 0f) settings?.copy(inputGain = 0f) else settings
        // Filtered PCM can still need the session limiter even with flat bands.
        val flat = !pcmFiltered && remaining?.flat == true
        val cap = flat && remaining.limiter

        // Lower before changing effects. Only raise after removing the old boost.
        if (next < attenuation) update(next, cap)
        updateEffect(if (flat) null else remaining)
        update(next, cap)
    }

    private fun update(next: Float, cap: Boolean) {
        if (next == attenuation && cap == limit) return
        attenuation = next
        limit = cap
        set(left, right)
    }

    fun reset() {
        attenuation = 1f
        limit = false
    }
}

interface EqualizerEffect {
    fun configure(settings: EqualizerSettings)
    fun close()
}

/** Per-player effect on an open, nonzero audio session. */
@RequiresApi(28)
class PlaybackEqualizer(private val session: Int) : EqualizerEffect {
    private var effect: DynamicsProcessing? = null
    private var applied: EqualizerSettings? = null
    private var channels = 0
    private var enhancer: LoudnessEnhancer? = null
    private var enhancerRefused = false

    override fun configure(settings: EqualizerSettings) {
        check(session > 0) { "No active audio session for equalizer" }
        if (settings.raiseOnly && raise(settings.inputGain)) {
            closeDynamics()
            return
        }
        closeEnhancer()
        val gains = settings.gains
        if (effect == null || applied?.gains?.size != gains.size || effect?.channelCount != channels) {
            close()
            // The constructor expands this template to the session's actual
            // mixer channels. The source file's channel count can differ.
            val config = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION, 2,
                true, gains.size, true, 1, false, 0, true,
            ).build()
            effect = DynamicsProcessing(0, session, config)
            channels = requireNotNull(effect).channelCount
            check(channels > 0) { "No output channels for equalizer" }
        } else if (settings == applied) {
            return
        }
        val dsp = requireNotNull(effect)
        if (settings.balance == 0f) {
            dsp.setInputGainAllChannelsTo(settings.inputGain)
        } else {
            for (channel in 0 until channels) {
                dsp.setInputGainbyChannel(channel, settings.channelGain(channel))
            }
        }
        settings.cutoffs().forEachIndexed { index, cutoff ->
            dsp.setPreEqBandAllChannelsTo(index, DynamicsProcessing.EqBand(true, cutoff, gains[index]))
        }
        val compressor = dsp.getMbcBandByChannelIndex(0, 0).apply {
            isEnabled = settings.compressor
            cutoffFrequency = 24000f
            attackTime = settings.attack
            releaseTime = settings.release
            threshold = settings.threshold
            ratio = settings.ratio
            kneeWidth = 6f
            noiseGateThreshold = -120f
            expanderRatio = 1f
            preGain = 0f
            postGain = 0f
        }
        dsp.setMbcBandAllChannelsTo(0, compressor)
        dsp.setLimiterAllChannelsTo(DynamicsProcessing.Limiter(
            true, settings.limiter, 0, 1f, 60f, 20f, EqualizerSettings.CEILING_DB, 0f,
        ))
        check(dsp.setEnabled(true) == 0) { "Device rejected the equalizer" }
        applied = settings
    }

    // DynamicsProcessing's limiter turns a loud song down as soon as it is
    // raised; this effect eases only what would clip. False when refused.
    private fun raise(gainDb: Float): Boolean {
        if (enhancerRefused) return false
        return try {
            val current = enhancer ?: LoudnessEnhancer(session).also { enhancer = it }
            current.setTargetGain((gainDb * 100).roundToInt())
            check(current.setEnabled(true) == AudioEffect.SUCCESS) { "Device rejected the raise" }
            true
        } catch (_: RuntimeException) {
            enhancerRefused = true
            closeEnhancer()
            false
        }
    }

    private fun closeEnhancer() {
        enhancer?.release()
        enhancer = null
    }

    private fun closeDynamics() {
        effect?.release()
        effect = null
        applied = null
        channels = 0
    }

    override fun close() {
        closeEnhancer()
        closeDynamics()
    }
}
