package com.zarz.mornye

import android.app.Activity
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Display
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.util.ViewUtils

/**
 * Flutter's Android vsync listener updates the engine clock when the display
 * changes rate. The Display exposed to Dart is a separate copy, normally
 * refreshed on configuration changes. A rate change alone need not cause one.
 */
internal class FlutterDisplayRefresh(private val activity: Activity) : DisplayManager.DisplayListener {
    private var manager: DisplayManager? = null
    private var engine: FlutterEngine? = null
    private val main = Handler(Looper.getMainLooper())
    private var publishedRate = 0f
    private val update = Runnable { refresh() }

    fun start(engine: FlutterEngine) {
        if (manager != null) return
        val displays = activity.getSystemService(DisplayManager::class.java) ?: return
        displays.registerDisplayListener(this, main)
        manager = displays
        this.engine = engine
        // The audio service can keep an engine alive across activities and
        // the display may have changed while the app was in the background.
        main.post(update)
    }

    fun stop() {
        manager?.unregisterDisplayListener(this)
        main.removeCallbacks(update)
        publishedRate = 0f
        manager = null
        engine = null
    }

    override fun onDisplayAdded(displayId: Int) {}
    override fun onDisplayRemoved(displayId: Int) {}

    override fun onDisplayChanged(displayId: Int) {
        if (displayId != Display.DEFAULT_DISPLAY || manager == null) return
        // Let Flutter's own listener update the engine's rate first.
        main.removeCallbacks(update)
        main.post(update)
    }

    private fun refresh() {
        val active = engine ?: return
        val display = manager?.getDisplay(Display.DEFAULT_DISPLAY) ?: return
        val rate = display.refreshRate
        // Publishing display metrics schedules a frame. Ignore duplicate
        // callbacks, brightness changes and transient rates during sleep.
        if (rate == publishedRate || rate <= 0f || !rate.isFinite()) return
        try {
            ViewUtils.calculateMaximumDisplayMetrics(activity, active)
            publishedRate = rate
        } catch (error: RuntimeException) {
            Log.w("Mornye", "Could not update Flutter display metrics", error)
        }
    }
}
