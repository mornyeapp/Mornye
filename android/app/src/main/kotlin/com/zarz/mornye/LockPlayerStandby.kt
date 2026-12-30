package com.zarz.mornye

import android.app.ActivityManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

internal const val LOCK_PLAYER_ENTRY = "lockScreenMain"

/**
 * Start Dart while music plays, before a quick off/on can race the activity.
 * No activity, plugins or song data are kept here. The next page takes sole
 * ownership of the engine and destroys it when it leaves.
 */
internal class LockPlayerStandby(private val eligible: () -> Boolean) {
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Runnable? = null
    private var engine: FlutterEngine? = null

    fun prepare(app: Context) {
        if (engine != null || pending != null) return
        val start = Runnable {
            pending = null
            if (!eligible() || app.getSystemService(ActivityManager::class.java).isLowRamDevice ||
                app.getSystemService(PowerManager::class.java).isPowerSaveMode
            ) return@Runnable
            try {
                val player = FlutterEngine(app, flutterRendererShellArgs(), false)
                engine = player
                // Dart can ask for its first picture before the page has a
                // channel. Deliver that request once the activity attaches.
                player.dartExecutor.binaryMessenger.enableBufferingIncomingMessages()
                player.navigationChannel.setInitialRoute("/")
                val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
                player.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, LOCK_PLAYER_ENTRY))
            } catch (error: RuntimeException) {
                release()
                Log.w("Mornye", "The lock screen player will start on demand", error)
            }
        }
        pending = start
        // Let play and unlock animations settle first.
        handler.postDelayed(start, 1000)
    }

    fun take(): FlutterEngine? {
        pending?.let { handler.removeCallbacks(it) }
        pending = null
        return engine.also { engine = null }
    }

    fun release() {
        val player = take() ?: return
        player.dartExecutor.binaryMessenger.disableBufferingIncomingMessages()
        player.destroy()
    }
}
