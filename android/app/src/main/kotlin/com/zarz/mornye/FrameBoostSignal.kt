package com.zarz.mornye

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Android 13 added the native performance hint calls the Dart side makes. */
internal fun frameBoostAllowed(sdk: Int, shown: Boolean, powerSave: Boolean): Boolean =
    sdk >= Build.VERSION_CODES.TIRAMISU && shown && !powerSave

/**
 * Tells Dart (services/frame_boost.dart) whether it may ask for processor speed when a movement
 * starts: only while the activity shows and battery saver is off. Without a word it never asks,
 * so an engine without an activity stays quiet.
 */
internal class FrameBoostSignal(private val context: Context) : BroadcastReceiver() {
    private var channel: MethodChannel? = null

    fun start(engine: FlutterEngine) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || channel != null) return
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        context.registerReceiver(
            this,
            IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
            Context.RECEIVER_NOT_EXPORTED,
        )
        send(shown = true)
    }

    fun stop() {
        if (channel == null) return
        context.unregisterReceiver(this)
        send(shown = false)
        channel = null
    }

    override fun onReceive(context: Context, intent: Intent) = send(shown = true)

    private fun send(shown: Boolean) {
        val powerSave = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode ?: true
        channel?.invokeMethod("allow", frameBoostAllowed(Build.VERSION.SDK_INT, shown, powerSave))
    }

    private companion object {
        const val CHANNEL = "com.zarz.mornye/frame_boost"
    }
}
