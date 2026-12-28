package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import xyz.luan.audioplayers.player.EqualizerEffect
import xyz.luan.audioplayers.player.EqualizerSettings
import xyz.luan.audioplayers.player.EqualizerVolume

class EqualizerSettingsTest {
    private val frequencies = listOf(60.0, 230.0, 910.0, 3600.0, 14000.0)

    private fun configuration(vararg extra: Pair<String, Any?>): Map<String, Any?> = mapOf(
        "enabled" to true,
        "gains" to listOf(1.0, -2.0, 0.0, 3.5, 24.0),
        "frequencies" to frequencies,
    ) + extra

    private class Effect(val session: Int) : EqualizerEffect {
        var settings: EqualizerSettings? = null
        var closed = false

        override fun configure(settings: EqualizerSettings) {
            check(!closed)
            this.settings = settings
        }

        override fun close() {
            check(!closed)
            closed = true
        }
    }

    @Test
    fun onlyAPlainRaiseSkipsTheBands() {
        val flat = "gains" to listOf(0.0, 0.0, 0.0, 0.0, 0.0)
        fun raise(vararg extra: Pair<String, Any?>) =
            requireNotNull(EqualizerSettings.parse(configuration(flat, "inputGain" to 6.0, *extra))).raiseOnly
        assertTrue(raise())
        assertFalse(raise("inputGain" to 0.0))
        assertFalse(raise("inputGain" to -3.0))
        assertFalse(raise("gains" to listOf(0.0, 0.0, 1.0, 0.0, 0.0)))
        assertFalse(raise("balance" to 0.2))
        assertFalse(raise("compressor" to true))
        assertFalse(raise("limiter" to false))
    }

    @Test
    fun restoredPresetWaitsForTheOutputAndUsesTheLatestSettings() {
        val effects = mutableListOf<Effect>()
        val eq = OutputEqualizer { Effect(it).also(effects::add) }
        val settings = requireNotNull(EqualizerSettings.parse(configuration()))
        eq.configure(settings)
        eq.sessionChanged(9)
        eq.configure(settings.copy(inputGain = -6f))
        assertTrue(effects.isEmpty())
        eq.opened(9)
        assertEquals(9, effects.single().session)
        assertEquals(-6f, effects.single().settings!!.inputGain, 0f)
        eq.configure(settings)
        assertEquals(settings, effects.single().settings)
        eq.closed()
        assertTrue(effects.single().closed)
        eq.opened(9)
        assertEquals(2, effects.size)
        assertEquals(settings, effects.last().settings)
    }

    @Test
    fun aSeekDefersOnlyTheSessionEffectUntilTheOutputIsReady() {
        val effects = mutableListOf<Effect>()
        val eq = OutputEqualizer { Effect(it).also(effects::add) }
        val preset = requireNotNull(EqualizerSettings.parse(configuration()))
        var gain = 1f
        val volume = EqualizerVolume { left, _ -> gain = left }
        eq.opened(7)
        eq.beginBuffering()
        volume.configure(preset.copy(inputGain = -24f), updateEffect = eq::configure)
        assertEquals(0.06309573f, gain, 0.000001f)
        assertTrue(effects.isEmpty())
        eq.opened(8)
        eq.closed()
        eq.ready()
        assertEquals(8, effects.single().session)
        assertEquals(preset, effects.single().settings)

        // A retained output has no second opened callback. Only the
        // latest preset should attach, without keeping the old boost.
        eq.beginBuffering()
        eq.configure(preset.copy(inputGain = 4f))
        eq.configure(preset.copy(inputGain = 2f))
        assertTrue(effects.single().closed)
        eq.ready()
        assertEquals(2, effects.size)
        assertEquals(2f, effects.last().settings!!.inputGain, 0f)
        eq.beginBuffering()
        eq.configure(null)
        eq.ready()
        assertTrue(effects.last().closed)
        assertEquals(2, effects.size)
    }

    @Test
    fun aLateReleaseDoesNotDetachTheNewOutputOrBindSessionZero() {
        val effects = mutableListOf<Effect>()
        val eq = OutputEqualizer { Effect(it).also(effects::add) }
        eq.opened(0)
        eq.configure(EqualizerSettings.parse(configuration()))
        assertTrue(effects.isEmpty())
        eq.sessionChanged(5)
        eq.opened(5)
        eq.closed()
        assertFalse(effects.single().closed)
        eq.sessionChanged(6)
        assertEquals(listOf(5, 6), effects.map { it.session })
        assertTrue(effects.first().closed)
        assertFalse(effects.last().closed)
        eq.configure(null)
        assertTrue(effects.last().closed)
        eq.closed()
        eq.configure(EqualizerSettings.parse(configuration()))
        eq.configure(null)
        eq.opened(7)
        assertEquals(2, effects.size)
    }

    @Test
    fun preampIsAppliedOnceWhileTheMixerOpensClosesAndChangesSession() {
        val effects = mutableListOf<Effect>()
        val eq = OutputEqualizer { Effect(it).also(effects::add) }
        val writes = mutableListOf<Pair<Float, Float>>()
        val volume = EqualizerVolume { left, right -> writes.add(left to right) }
        val preset = requireNotNull(EqualizerSettings.parse(configuration(
            "inputGain" to -24.0, "balance" to 0.25, "compressor" to true,
        )))
        volume.set(1f, 0.5f)
        repeat(3) { volume.configure(preset, updateEffect = eq::configure) }
        assertTrue(effects.isEmpty())
        assertEquals(0.06309573f, writes.last().first, 0.000001f)
        assertEquals(writes.last().first / 2, writes.last().second, 0f)
        eq.opened(7)
        eq.closed()
        eq.opened(8)
        eq.sessionChanged(9)
        assertEquals(2, writes.size)
        assertEquals(3, effects.size)
        for (effect in effects) assertEquals(preset.copy(inputGain = 0f), effect.settings)
        volume.set(0f, 0f)
        assertEquals(0f to 0f, writes.last())
        volume.set(0.25f, 0.5f)
        assertEquals(0.25f * 0.06309573f, writes.last().first, 0.000001f)
        volume.configure(null, updateEffect = eq::configure)
        assertTrue(effects.last().closed)
        assertEquals(0.25f to 0.5f, writes.last())
    }

    @Test
    fun failedEffectsNeverReleaseTheCutAndBoostStaysOnTheMixer() {
        val preset = requireNotNull(EqualizerSettings.parse(configuration("inputGain" to -48.0)))
        var level = 1f
        val volume = EqualizerVolume { left, _ -> level = left }
        assertThrows(IllegalStateException::class.java) {
            volume.configure(preset) {
                assertEquals(0.00398107f, level, 0.000001f)
                error("Output unavailable")
            }
        }
        volume.set(0.5f)
        assertEquals(0.5f * 0.00398107f, level, 0.000001f)
        val boost = preset.copy(inputGain = 6f)
        volume.configure(boost) {
            assertEquals(boost, it)
            assertEquals(0.5f * 0.00398107f, level, 0.000001f)
        }
        assertEquals(0.5f, level, 0f)
    }

    @Test
    fun aFlatCutRespectsTheCeilingWithoutStackingOrDiscardingThePcmLimiter() {
        val flat = requireNotNull(EqualizerSettings.parse(configuration("gains" to List(5) { 0.0 })))
        var level = 1f
        val volume = EqualizerVolume { left, _ -> level = left }
        volume.configure(flat.copy(inputGain = -0.25f)) { assertNull(it) }
        assertEquals(0.9440609f, level, 0.000001f)
        volume.configure(flat.copy(inputGain = -24f)) { assertNull(it) }
        assertEquals(0.06309573f, level, 0.000001f)
        volume.configure(flat, pcmFiltered = true) { assertEquals(flat, it) }
        assertEquals(1f, level, 0f)
    }

    @Test
    fun onlyNeutralSettingsMayBypassTheSessionEffect() {
        val flat = requireNotNull(EqualizerSettings.parse(configuration("gains" to List(5) { 0.0 })))
        assertTrue(flat.flat)
        assertTrue(flat.copy(limiter = false).flat)
        assertFalse(flat.copy(inputGain = -1f).flat)
        assertFalse(flat.copy(inputGain = 3f).flat)
        assertFalse(flat.copy(balance = -0.1f).flat)
        assertFalse(flat.copy(compressor = true).flat)
        assertFalse(flat.copy(gains = listOf(0f, 0f, 0.1f, 0f, 0f)).flat)
    }

    @Test
    fun mediaPlayerOnlyCapsTheTopHalfDecibelAndPreservesBalance() {
        assertEquals(1f, EqualizerSettings.volumeScale(0f, 0f), 0f)
        assertEquals(1f, EqualizerSettings.volumeScale(0.8f, 0.9f), 0f)
        val scale = EqualizerSettings.volumeScale(1f, 0.5f)
        assertEquals(0.9440609f, scale, 0.000001f)
        assertEquals(scale, EqualizerSettings.volumeScale(0.5f, 1f), 0f)
        assertEquals(0.9440609f, EqualizerSettings.volumeScale(0f, 0.97f) * 0.97f, 0.000001f)
    }

    @Test
    fun disabledConfigurationTurnsTheEffectOff() {
        assertNull(EqualizerSettings.parse(mapOf("enabled" to false)))
        assertNull(EqualizerSettings.parse(emptyMap()))
    }

    @Test
    fun parsesBandsAndDefaults() {
        val settings = requireNotNull(EqualizerSettings.parse(configuration()))
        assertEquals(listOf(1f, -2f, 0f, 3.5f, 24f), settings.gains)
        assertEquals(0f, settings.inputGain)
        assertEquals(0f, settings.balance)
        assertFalse(settings.compressor)
        assertEquals(10f, settings.attack)
        assertEquals(150f, settings.release)
        assertEquals(-18f, settings.threshold)
        assertEquals(3f, settings.ratio)
        assertTrue(settings.limiter)
        val cutoffs = settings.cutoffs()
        assertEquals(5, cutoffs.size)
        assertEquals(kotlin.math.sqrt(60f * 230f), cutoffs[0], 0.001f)
        assertEquals(24000f, cutoffs.last())
    }

    @Test
    fun clampsOptionalValuesAndFoldsBalanceIntoChannelGain() {
        val settings = requireNotNull(EqualizerSettings.parse(configuration(
            "inputGain" to 30.0,
            "balance" to 0.5,
            "compressor" to true,
            "attack" to 0.0,
            "ratio" to 50.0,
            "limiter" to false,
        )))
        assertEquals(12f, settings.inputGain)
        assertEquals(1f, settings.attack)
        assertEquals(20f, settings.ratio)
        assertTrue(settings.compressor)
        assertFalse(settings.limiter)
        assertEquals(12f + 20f * kotlin.math.log10(0.5f), settings.channelGain(0), 0.001f)
        assertEquals(12f, settings.channelGain(1), 0.001f)
    }

    @Test
    fun rejectsInvalidBands() {
        val invalid = listOf(
            mapOf("enabled" to true, "frequencies" to frequencies),
            mapOf("enabled" to true, "gains" to listOf(0.0, 0.0, 0.0, 0.0, 0.0)),
            configuration("gains" to listOf(0.0, 0.0, 0.0, 0.0)),
            configuration("gains" to listOf(0.0, 0.0, 0.0, 0.0, 25.0)),
            configuration("frequencies" to listOf(60.0, 230.0, 230.0, 3600.0, 14000.0)),
            configuration("frequencies" to listOf(0.0, 230.0, 910.0, 3600.0, 14000.0)),
            configuration("balance" to Double.NaN),
        )
        for (data in invalid) {
            val failure = runCatching { EqualizerSettings.parse(data) }.exceptionOrNull()
            assertTrue("Expected rejection of $data", failure is IllegalArgumentException || failure is IllegalStateException)
        }
    }
}
