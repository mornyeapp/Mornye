package com.zarz.mornye

import android.app.SearchManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hands what the system asks for to lib/services/app_actions.dart: icon
 * shortcuts, the Quick Settings tile, the assistant's play requests and the
 * buttons of progress notifications.
 */
internal object AppActionBridge : FlutterEngine.EngineLifecycleListener {
    const val EXTRA_ACTION = "com.zarz.mornye.extra.APP_ACTION"

    /** Ids of AppAction in Dart, in the order the icon's menu shows them. */
    val ids = listOf("shuffle", "loved", "recognize", "search")

    /** The page download notifications open, a NotificationPage in Dart. */
    const val PAGE_DOWNLOADS = "downloads"

    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var ready = false
    private var pending: Pair<String, Any?>? = null

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        if (engine !== flutterEngine) {
            engine?.removeEngineLifecycleListener(this)
            engine = flutterEngine
            flutterEngine.addEngineLifecycleListener(this)
            ready = false
        }
        val app = context.applicationContext
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/app_actions").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        ready = true
                        result.success(null)
                        pending?.let { (method, argument) -> send(method, argument) }
                        pending = null
                    }
                    "titles" -> {
                        AppShortcuts.publish(app, call.arguments as? Map<*, *>)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onPreEngineRestart() {
        ready = false
    }

    override fun onEngineWillDestroy() {
        ready = false
        channel = null
        pending = null
        engine = null
    }

    /** Runs what [intent] asks for once; a request made before Dart is up waits for it. */
    fun handleIntent(intent: Intent?) {
        val request = requestOf(intent) ?: return
        intent?.removeExtra(EXTRA_ACTION)
        // Opened again from Recents, the task still carries its first intent.
        if (intent != null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        if (!send(request.first, request.second)) pending = request
    }

    private fun requestOf(intent: Intent?): Pair<String, Any?>? {
        if (intent == null) return null
        if (intent.action == MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH) {
            val query = intent.getStringExtra(SearchManager.QUERY).orEmpty()
            val focus = intent.getStringExtra(MediaStore.EXTRA_MEDIA_FOCUS)
            // The browser service receives the same key from Android Auto.
            val extras = if (focus == null) emptyMap() else mapOf(MediaStore.EXTRA_MEDIA_FOCUS to focus)
            intent.action = Intent.ACTION_MAIN
            return "play" to mapOf("query" to query, "extras" to extras)
        }
        Handoff.request(intent)?.let { return "continue" to it }
        val id = intent.getStringExtra(EXTRA_ACTION) ?: return null
        return when (id) {
            PAGE_DOWNLOADS -> "page" to id
            in ids -> "run" to id
            else -> null
        }
    }

    /**
     * Returns false when the app is not up to answer. [completion] learns
     * whether it found something to do.
     */
    fun send(method: String, argument: Any?, completion: (Boolean) -> Unit = {}): Boolean {
        val bridge = channel ?: return false
        if (!ready) return false
        var finished = false
        fun finish(done: Boolean) {
            if (finished) return
            finished = true
            completion(done)
        }
        main.postDelayed({ finish(false) }, 8500)
        bridge.invokeMethod(method, argument, object : MethodChannel.Result {
            override fun success(result: Any?) = finish(result == true)
            override fun error(code: String, message: String?, details: Any?) = finish(false)
            override fun notImplemented() = finish(false)
        })
        return true
    }
}

/** The buttons of the download and background work notifications. */
class WorkControlReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val pending = goAsync()
        val finish = { pending.finish() }
        when (val action = intent.action) {
            ACTION_CANCEL_WORK -> {
                val kind = intent.getStringExtra(EXTRA_KIND).orEmpty()
                if (!AppActionBridge.send("cancelWork", kind) { finish() }) finish()
            }
            ACTION_PAUSE, ACTION_RESUME, ACTION_CANCEL -> {
                val control = when (action) {
                    ACTION_PAUSE -> "pause"
                    ACTION_RESUME -> "resume"
                    else -> "cancel"
                }
                val sent = AppActionBridge.send("downloads", control) { done ->
                    if (!done) withoutApp(app, control)
                    finish()
                }
                if (!sent) {
                    withoutApp(app, control)
                    finish()
                }
            }
            else -> finish()
        }
    }

    /** The service's own queue goes on without the app; a leftover notice opens it. */
    private fun withoutApp(context: Context, control: String) {
        if (DownloadService.ownsQueue) {
            when (control) {
                "pause" -> DownloadService.pauseNativeQueue(context)
                "resume" -> DownloadService.resumeNativeQueue(context)
                else -> DownloadService.cancelNativeQueue(context)
            }
        } else if (control == "resume") {
            DownloadService.showPaused(context, songs = 0)
        } else {
            NotificationManagerCompat.from(context).cancel(DownloadService.DOWNLOAD_RESULT_NOTIFICATION_ID)
        }
    }

    companion object {
        const val ACTION_PAUSE = "com.zarz.mornye.action.DOWNLOADS_PAUSE"
        const val ACTION_RESUME = "com.zarz.mornye.action.DOWNLOADS_RESUME"
        const val ACTION_CANCEL = "com.zarz.mornye.action.DOWNLOADS_CANCEL"
        const val ACTION_CANCEL_WORK = "com.zarz.mornye.action.CANCEL_WORK"
        const val EXTRA_KIND = "kind"
    }
}
