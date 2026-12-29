package com.zarz.mornye

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import com.mornye.backend.ExtensionEnvironment

internal fun pauseOptionalWork(powerSave: Boolean, thermalStatus: Int?, batteryHealth: Int?): Boolean {
    if (powerSave || batteryHealth == BatteryManager.BATTERY_HEALTH_OVERHEAT) return true
    // On older phones we only have a battery health signal. Wait for a good sample.
    if (thermalStatus == null) return batteryHealth != BatteryManager.BATTERY_HEALTH_GOOD
    return thermalStatus != PowerManager.THERMAL_STATUS_NONE
}

/** One observer for the native owner, including service-owned downloads. */
internal class OptionalWorkPowerMonitor(
    private val context: Context,
    private val environment: ExtensionEnvironment,
) : AutoCloseable {
    private var closed = false
    private var constrained = true
    private var batteryHealth: Int? = null
    private var unregisterThermal: (() -> Unit)? = null
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = update(intent)
    }

    @Synchronized
    fun start() {
        try {
            val activity = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val memory = ActivityManager.MemoryInfo().also { activity.getMemoryInfo(it) }
            constrained = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || activity.isLowRamDevice ||
                memory.totalMem <= 4L * 1024 * 1024 * 1024 || Runtime.getRuntime().availableProcessors() <= 4
            val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            filter.addAction(Intent.ACTION_BATTERY_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                val listener = PowerManager.OnThermalStatusChangedListener { update(thermalStatus = it) }
                power.addThermalStatusListener(listener)
                unregisterThermal = { power.removeThermalStatusListener(listener) }
            }
            val sticky = if (Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                context.registerReceiver(receiver, filter)
            }
            update(sticky)
        } catch (_: Exception) {
            // No reliable monitoring. Rust defaults to paused on mobile.
            close()
        }
    }

    @Synchronized
    private fun update(intent: Intent? = null, thermalStatus: Int? = null) {
        if (closed) return
        if (intent?.action == Intent.ACTION_BATTERY_CHANGED) {
            val health = intent.getIntExtra(BatteryManager.EXTRA_HEALTH, BatteryManager.BATTERY_HEALTH_UNKNOWN)
            if (batteryHealth == health) return
            batteryHealth = health
        }
        val paused = runCatching {
            val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                thermalStatus ?: power.currentThermalStatus
            } else null
            pauseOptionalWork(power.isPowerSaveMode, thermal, batteryHealth)
        }.getOrDefault(true)
        environment.setOptionalWorkPower(paused, constrained)
    }

    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        environment.setOptionalWorkPower(true, true)
        runCatching { unregisterThermal?.invoke() }
        runCatching { context.unregisterReceiver(receiver) }
        environment.close()
    }
}
