package com.zarz.mornye

import android.content.SharedPreferences
import android.hardware.usb.UsbDevice
import java.security.MessageDigest
import kotlin.math.roundToInt

/**
 * One private preference per DAC, never sent across the Flutter channel. No
 * entry means use the hardware. The transient USB device ID guards commands
 * while plugged in, but is not stable enough to key a saved level.
 */
internal class UsbSoftwareVolume private constructor(
    initial: Int?,
    private val save: (Int?) -> Unit,
) {
    private var step = initial
    val enabled get() = step != null
    val db get() = step?.let { MIN_DB + it * STEP_DB }

    /** No token when adjusting the next track before USB playback starts. */
    fun control(deviceId: Int, token: Int? = null): Map<String, Any> = buildMap {
        put("deviceId", deviceId)
        token?.let { put("token", it) }
        put("available", true)
        put("blocked", false)
        put("software", true)
        put("minDb", MIN_DB)
        put("maxDb", 0.0)
        put("stepDb", STEP_DB)
        put("currentDb", checkNotNull(db))
    }

    fun select(on: Boolean, playing: Boolean, apply: (Double) -> Unit) {
        if (on == enabled) return
        // Dropping a cut could abruptly raise the level of live headphones.
        check(on || !playing) { "pause_required" }
        val next = if (on) START_STEP else null
        apply(if (on) MIN_DB + START_STEP * STEP_DB else 0.0)
        step = next
        save(next)
    }

    fun change(value: Double, apply: (Double) -> Unit) {
        check(enabled && value.isFinite()) { "Invalid software volume" }
        val next = ((value.coerceIn(MIN_DB, 0.0) - MIN_DB) / STEP_DB).roundToInt()
        if (step == next) return
        apply(MIN_DB + next * STEP_DB)
        step = next
        save(next)
    }

    companion object {
        const val MIN_DB = -96.0
        const val STEP_DB = 0.5
        private const val START_STEP = 96 // -48 dB on the first use
        private const val UNITY = 192

        fun load(prefs: SharedPreferences, device: UsbDevice): UsbSoftwareVolume {
            // Called only after checking USB permission, on the source worker.
            val serial = device.serialNumber?.trim()?.takeIf { it.isNotEmpty() }
            return load(prefs, device.vendorId, device.productId, serial)
        }

        internal fun load(prefs: SharedPreferences, vendor: Int, product: Int, serial: String?): UsbSoftwareVolume {
            val key = key(vendor, product, serial)
            val saved = if (prefs.contains(key)) prefs.getInt(key, 0) else null
            return restore(saved, serial != null) { level ->
                val editor = prefs.edit()
                if (level == null) editor.remove(key) else editor.putInt(key, level)
                editor.apply()
            }
        }

        // Before permission Android hides the serial. If any DAC of this
        // model has a saved cut, a refusal must not use unattenuated PCM.
        internal fun mayApply(keys: Set<String>, vendor: Int, product: Int): Boolean =
            keys.any { it.startsWith("$vendor:$product:") }

        internal fun key(vendor: Int, product: Int, serial: String?): String =
            "$vendor:$product:" + MessageDigest.getInstance("SHA-256")
                .digest("$vendor:$product:${serial.orEmpty()}".toByteArray()).toHexString()

        internal fun restore(saved: Int?, identified: Boolean, save: (Int?) -> Unit): UsbSoftwareVolume {
            // Identical dongles without serial numbers cannot be told apart
            // after unplugging. Never restore a loud level to a different one.
            val maximum = if (identified) UNITY else START_STEP
            val level = saved?.let { if (it in 0..UNITY) it.coerceAtMost(maximum) else 0 }
            return UsbSoftwareVolume(level, save)
        }
    }
}
