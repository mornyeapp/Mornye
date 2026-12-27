package com.zarz.mornye

import android.content.Context
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel

/** Confirms whether lyrics should keep controls available on Android.
 * A semantics query alone can set Flutter's accessible navigation flag.
 * Include switch services without touch exploration, without reading names.
 */
internal class LyricsAccessibilityPlugin : FlutterPlugin, EventChannel.StreamHandler {
    private lateinit var context: Context
    private lateinit var channel: EventChannel
    private var sink: EventChannel.EventSink? = null
    private val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) = publish()
    }
    private val touchListener = AccessibilityManager.TouchExplorationStateChangeListener { publish() }
    private val manager: AccessibilityManager
        get() = context.getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = EventChannel(binding.binaryMessenger, "com.zarz.mornye/lyrics_accessibility")
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        try {
            context.contentResolver.registerContentObserver(
                Settings.Secure.getUriFor(Settings.Secure.ACCESSIBILITY_ENABLED), false, observer,
            )
            manager.addTouchExplorationStateChangeListener(touchListener)
            publish()
        } catch (_: RuntimeException) {
            onCancel(null)
            events.success(true)
        }
    }

    private fun publish() {
        val events = sink ?: return
        val active = try {
            manager.isTouchExplorationEnabled || Settings.Secure.getInt(
                context.contentResolver, Settings.Secure.ACCESSIBILITY_ENABLED, 1,
            ) != 0
        } catch (_: RuntimeException) {
            true
        }
        events.success(active)
    }

    override fun onCancel(arguments: Any?) {
        if (sink == null) return
        sink = null
        runCatching { context.contentResolver.unregisterContentObserver(observer) }
        runCatching { manager.removeTouchExplorationStateChangeListener(touchListener) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        onCancel(null)
        channel.setStreamHandler(null)
    }
}
