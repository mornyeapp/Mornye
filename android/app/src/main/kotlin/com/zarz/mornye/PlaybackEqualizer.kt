package com.zarz.mornye

import xyz.luan.audioplayers.player.EqualizerEffect
import xyz.luan.audioplayers.player.EqualizerSettings

/**
 * A session ID can exist before its AudioTrack. An effect created that early
 * can be configured for stereo even when Android later routes the session
 * through a multichannel spatializer. Keep the settings, not a detached effect.
 *
 * All calls run on the player looper. Media3 releases outputs asynchronously,
 * so the old track's release can follow the new track's initialization.
 */
internal class OutputEqualizer(private val create: (Int) -> EqualizerEffect) {
    private var outputs = 0
    private var session = 0
    private var settings: EqualizerSettings? = null
    private var effect: EqualizerEffect? = null

    fun configure(next: EqualizerSettings?) {
        settings = next
        if (next == null) detach() else applySettings()
    }

    fun opened(sessionId: Int) {
        outputs++
        if (session != sessionId) detach()
        session = sessionId
        applySettings()
    }

    fun sessionChanged(sessionId: Int) {
        if (outputs == 0 || session == sessionId) return
        detach()
        session = sessionId
        applySettings()
    }

    fun closed() {
        if (outputs == 0) return
        if (--outputs == 0) detach()
    }

    private fun applySettings() {
        val next = settings ?: return
        if (outputs == 0 || session <= 0) return
        val current = effect ?: create(session).also { effect = it }
        current.configure(next)
    }

    private fun detach() {
        val current = effect
        effect = null
        current?.close()
    }
}
