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
    private var buffering = false
    private var settings: EqualizerSettings? = null
    private var effect: EqualizerEffect? = null

    fun configure(next: EqualizerSettings?) {
        // A seek can invalidate the old mixer before its release callback.
        // Keep the volume cut on the player, but never leave a stale boost
        // attached while waiting to bind the new preset.
        if (next == null || (buffering && next != settings)) detach()
        settings = next
        applySettings()
    }

    fun beginBuffering() {
        buffering = true
    }

    fun ready() {
        if (!buffering) return
        buffering = false
        // A short seek or rebuffer can keep the existing AudioTrack.
        if (effect == null) applySettings()
    }

    fun opened(sessionId: Int) {
        buffering = false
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
        if (buffering || outputs == 0 || session <= 0) return
        val current = effect ?: create(session).also { effect = it }
        current.configure(next)
    }

    private fun detach() {
        val current = effect
        effect = null
        current?.close()
    }
}
