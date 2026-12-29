package com.zarz.mornye

import android.app.SearchManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.app.NotificationManagerCompat
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.resume
import kotlin.time.Duration.Companion.seconds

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

    /** The lock screens to choose from, also a NotificationPage. */
    const val PAGE_LOCK_LOOK = "lockLook"

    /** A tapped notice: a NotificationLink in Dart, and the button if it was one. */
    const val EXTRA_NOTICE = "com.zarz.mornye.extra.NOTICE"
    const val EXTRA_BUTTON = "com.zarz.mornye.extra.BUTTON"

    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var ready = false
    private var pending: Pair<String, Any?>? = null

    /** Up before [ready] when the player runs without the app's pages. */
    private val playerReady = MutableStateFlow(false)

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        if (engine !== flutterEngine) {
            engine?.removeEngineLifecycleListener(this)
            engine = flutterEngine
            flutterEngine.addEngineLifecycleListener(this)
            ready = false
            playerReady.value = false
        }
        val app = context.applicationContext
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/app_actions").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        ready = true
                        playerReady.value = true
                        result.success(null)
                        pending?.let { (method, argument) -> send(method, argument) }
                        pending = null
                    }
                    "playerReady" -> {
                        playerReady.value = true
                        result.success(null)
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
        playerReady.value = false
    }

    override fun onEngineWillDestroy() {
        ready = false
        playerReady.value = false
        channel = null
        pending = null
        engine = null
    }

    /** Runs what [intent] asks for once; a request made before Dart is up waits for it. */
    fun handleIntent(intent: Intent?) {
        val request = requestOf(intent) ?: return
        intent?.removeExtra(EXTRA_ACTION)
        intent?.removeExtra(EXTRA_NOTICE)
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
        intent.getStringExtra(EXTRA_NOTICE)?.let {
            return "notice" to mapOf("link" to it, "button" to intent.getStringExtra(EXTRA_BUTTON).orEmpty())
        }
        val id = intent.getStringExtra(EXTRA_ACTION) ?: return null
        return when (id) {
            PAGE_DOWNLOADS, PAGE_LOCK_LOOK -> "page" to id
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

    /**
     * Plays what an assistant asks for, starting the player without the app's
     * pages if need be. Returns the song's title and artist, null when the
     * Library has no such music.
     */
    suspend fun ask(context: Context, query: String, kind: String?): Map<*, *>? = withContext(Dispatchers.Main) {
        AudioServicePlugin.getFlutterEngine(context.applicationContext)
        withTimeout(25.seconds) {
            playerReady.first { it }
            val focus = kind?.let { mapOf(MediaStore.EXTRA_MEDIA_FOCUS to "vnd.android.cursor.item/$it") }
            suspendCancellableCoroutine { answer ->
                channel?.invokeMethod(
                    "ask",
                    mapOf("query" to query, "extras" to focus.orEmpty()),
                    object : MethodChannel.Result {
                        override fun success(result: Any?) = answer.resume(result as? Map<*, *>)
                        override fun error(code: String, message: String?, details: Any?) = answer.resume(null)
                        override fun notImplemented() = answer.resume(null)
                    },
                ) ?: answer.resume(null)
            }
        }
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
            ACTION_NOTICE -> {
                NotificationManagerCompat.from(app).cancel(intent.getIntExtra(EXTRA_ID, 0))
                val link = intent.getStringExtra(AppActionBridge.EXTRA_NOTICE).orEmpty()
                val button = intent.getStringExtra(AppActionBridge.EXTRA_BUTTON).orEmpty()
                if (button == VersionNotice.BUTTON_SKIP) VersionNotice.skip(app, link)
                if (!AppActionBridge.send("notice", mapOf("link" to link, "button" to button)) { finish() }) finish()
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
            DownloadQueueWidgetProvider.push(context, null)
        }
    }

    companion object {
        const val ACTION_PAUSE = "com.zarz.mornye.action.DOWNLOADS_PAUSE"
        const val ACTION_RESUME = "com.zarz.mornye.action.DOWNLOADS_RESUME"
        const val ACTION_CANCEL = "com.zarz.mornye.action.DOWNLOADS_CANCEL"
        const val ACTION_CANCEL_WORK = "com.zarz.mornye.action.CANCEL_WORK"
        const val EXTRA_KIND = "kind"

        /** A button that settles a notice without opening the app. */
        const val ACTION_NOTICE = "com.zarz.mornye.action.NOTICE_BUTTON"
        const val EXTRA_ID = "id"
    }
}
