package com.zarz.mornye

import android.content.Intent
import android.os.Build
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal fun MainActivity.registerConcertCalendarChannel(messenger: BinaryMessenger) {
    concertCalendarChannel = MethodChannel(messenger, "com.zarz.mornye/concert_calendar").also { channel ->
        channel.setMethodCallHandler { call, result ->
            if (call.method != "add") {
                result.notImplemented()
            } else {
                val start = call.argument<Number>("start")?.toLong()
                if (start == null) {
                    result.success(false)
                } else {
                    val suppliedEnd = call.argument<Number>("end")?.toLong()
                    val end = suppliedEnd?.takeIf { it > start } ?: (start + 3600000)
                    try {
                        startActivity(Intent(Intent.ACTION_INSERT).apply {
                            data = android.provider.CalendarContract.Events.CONTENT_URI
                            putExtra(android.provider.CalendarContract.Events.TITLE, call.argument<String>("title"))
                            putExtra(android.provider.CalendarContract.Events.EVENT_LOCATION, call.argument<String>("location"))
                            putExtra(android.provider.CalendarContract.Events.DESCRIPTION, call.argument<String>("url"))
                            putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
                            putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, end)
                        })
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
            }
        }
    }
}

internal fun MainActivity.registerAudioOutputChannel(messenger: BinaryMessenger) {
    audioOutputChannel = MethodChannel(messenger, "com.zarz.mornye/audio_output").also { channel ->
        channel.setMethodCallHandler { call, result ->
            if (call.method != "show") {
                result.notImplemented()
            } else {
                try {
                    val shown = Build.VERSION.SDK_INT >= 34 && try {
                        android.media.MediaRouter2.getInstance(this).showSystemOutputSwitcher()
                    } catch (_: Exception) {
                        false
                    }
                    if (!shown) {
                        // Older releases and unavailable system pickers still offer Bluetooth settings.
                        startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
                    }
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }
        }
    }
}

// Tells Dart whether a surface shows the app; Impeller GLES can crash on a
// raster snapshot without one (RasterSnapshots in Dart).
internal fun MainActivity.registerSurfaceChannel(flutterEngine: FlutterEngine) {
    val renderer = flutterEngine.renderer
    val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/surface")
    channel.setMethodCallHandler { call, result ->
        if (call.method == "displayed") {
            result.success(renderer.isDisplayingFlutterUi)
        } else {
            result.notImplemented()
        }
    }
    val listener = object : FlutterUiDisplayListener {
        override fun onFlutterUiDisplayed() {
            channel.invokeMethod("displayed", true)
        }

        override fun onFlutterUiNoLongerDisplayed() {
            channel.invokeMethod("displayed", false)
        }
    }
    renderer.addIsDisplayingFlutterUiListener(listener)
    surfaceChannel = channel
    surfaceRenderer = renderer
    surfaceListener = listener
}

internal fun MainActivity.unregisterSurfaceChannel() {
    surfaceListener?.let { surfaceRenderer?.removeIsDisplayingFlutterUiListener(it) }
    surfaceChannel?.setMethodCallHandler(null)
    surfaceChannel = null
    surfaceRenderer = null
    surfaceListener = null
}

// Kept for the process: the Flutter engine outlives the activity and does
// not ask again when a new one opens.
private var statusBarHidden = false

internal fun MainActivity.registerSystemBarsChannel(messenger: BinaryMessenger) {
    systemBarsChannel = MethodChannel(messenger, "com.zarz.mornye/system_bars").also { channel ->
        channel.setMethodCallHandler { call, result ->
            if (call.method != "hideStatusBar") {
                result.notImplemented()
            } else {
                statusBarHidden = call.arguments as? Boolean ?: false
                applyStatusBar()
                result.success(null)
            }
        }
    }
}

// Flutter rewrites the window's flags on resume, which shows the bar again
// on Android 10 and older.
internal fun MainActivity.keepStatusBarHidden() {
    if (statusBarHidden) applyStatusBar()
}

// Hides the status bar alone and leaves the window edge to edge. A swipe
// from the top shows the bar for a moment.
private fun MainActivity.applyStatusBar() {
    val hidden = statusBarHidden
    if (Build.VERSION.SDK_INT >= 28) {
        // Android 14 and older otherwise leave a black band over the cutout.
        val mode = if (hidden) {
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        } else {
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
        }
        if (window.attributes.layoutInDisplayCutoutMode != mode) {
            window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = mode }
        }
    }
    val controller = WindowCompat.getInsetsController(window, window.decorView)
    if (hidden) {
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.statusBars())
    } else {
        controller.show(WindowInsetsCompat.Type.statusBars())
    }
}
