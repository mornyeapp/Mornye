package com.zarz.mornye

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.Locale

/** Whether a page with this [look] and [state] belongs over the lock screen. */
internal fun wantsLockPlayer(look: Map<*, *>?, state: Map<*, *>?): Boolean =
    look?.get("enabled") == true &&
        state?.get("song") != null &&
        (state["playing"] == true || look["whilePaused"] == true)

/** A late activity must not cover the unlocked phone. */
internal fun mayOpenLockPlayer(wanted: Boolean, lit: Boolean, locked: Boolean) =
    wanted && (!lit || locked)

/** Makers with a "Show on lock screen" permission of their own, which apps cannot read. */
internal fun hasOwnLockScreenPermission(manufacturer: String): Boolean =
    manufacturer.lowercase(Locale.ROOT) in
        setOf("xiaomi", "redmi", "poco", "oppo", "realme", "vivo", "iqoo", "huawei", "honor")

/**
 * Brings the player over the lock screen and takes it away again. The app's engine says what
 * plays and how the page looks; [LockPlayerActivity] shows it in an engine of its own, since
 * this one belongs to the app's window.
 */
internal object LockPlayer : FlutterEngine.EngineLifecycleListener {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var receiver: BroadcastReceiver? = null
    private var page: LockPlayerActivity? = null
    private var opening = false
    private val main = Handler(Looper.getMainLooper())
    private val checkPage = Runnable {
        opening = false
        page?.takeUnless { it.painted }?.leave()
    }
    private val standby = LockPlayerStandby {
        val app = context
        app != null && page == null && !opening && wanted() && isLit() && !isLocked() && isAllowed(app)
    }

    /** The app's own window. */
    var window: WeakReference<Activity>? = null

    /** What the page shows, as the app last told it. */
    private val shown = HashMap<String, Any?>()

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        if (engine !== flutterEngine) {
            engine?.removeEngineLifecycleListener(this)
            engine = flutterEngine
            flutterEngine.addEngineLifecycleListener(this)
        }
        val app = context.applicationContext
        this.context = app
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/lock_player").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "look", "state", "lyrics", "film" -> {
                        take(call.method, call.arguments)
                        result.success(null)
                    }
                    "permission" -> result.success(
                        mapOf(
                            "allowed" to isAllowed(app),
                            "maker" to hasOwnLockScreenPermission(Build.MANUFACTURER),
                        )
                    )
                    "askPermission" -> {
                        open(app, Settings.ACTION_MANAGE_OVERLAY_PERMISSION)
                        result.success(null)
                    }
                    "appInfo" -> {
                        open(app, Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onPreEngineRestart() = forget()

    override fun onEngineWillDestroy() {
        forget()
        channel = null
        engine = null
    }

    /** The app is gone, and with it the player. */
    private fun forget() {
        shown.clear()
        opening = false
        main.removeCallbacks(checkPage)
        releaseStandby()
        page?.leave()
        listen(false)
    }

    internal fun take(what: String, value: Any?) {
        shown[what] = value
        page?.show(mapOf(what to value))
        if (what == "look") listen((value as? Map<*, *>)?.get("enabled") == true)
        if (what != "look" && what != "state") return
        // Music can start or stop from a headset while the screen is off.
        if (!isLit()) {
            review()
        } else {
            if (receiver == null || (shown["state"] as? Map<*, *>)?.get("song") == null) {
                opening = false
                page?.leave()
            }
            prepare()
        }
    }

    internal fun wanted() =
        wantsLockPlayer(shown["look"] as? Map<*, *>, shown["state"] as? Map<*, *>)

    private fun prepare() {
        // An idle player can remain paused indefinitely. Keep no spare
        // engine then, even if the page is allowed to show paused songs.
        if (!wanted() || (shown["state"] as? Map<*, *>)?.get("playing") != true) {
            releaseStandby()
        } else if (page == null && !opening) {
            context?.let(standby::prepare)
        }
    }

    fun takeStandby() = standby.take()

    fun releaseStandby() = standby.release()

    fun canOpen() = mayOpenLockPlayer(wanted(), isLit(), isLocked())

    /** With the screen off: brings the page, or takes it away. */
    private fun review() {
        val app = context ?: return
        if (!wanted()) {
            opening = false
            releaseStandby()
            page?.leave()
        } else if (page == null && !opening && isAllowed(app)) {
            // Nobody sees it start, and it is there when the screen turns on.
            val intent = Intent(app, LockPlayerActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION or
                    Intent.FLAG_ACTIVITY_NO_USER_ACTION
            )
            try {
                opening = true
                app.startActivity(intent)
            } catch (error: RuntimeException) {
                opening = false
                Log.w("Mornye", "Could not open the lock screen player", error)
            }
        }
    }

    private fun screenOn() {
        // Without a lock, or before it locks, there is nothing to stand in for.
        if (!isLocked()) return unlocked()
        page?.show(mapOf("awake" to true))
        // A page that cannot start must not cover the phone's lock screen.
        main.removeCallbacks(checkPage)
        if (opening || page?.painted == false) main.postDelayed(checkPage, 2500)
    }

    private fun unlocked() {
        opening = false
        main.removeCallbacks(checkPage)
        page?.leave()
        prepare()
    }

    /** The page has started, in [activity]. */
    fun opened(activity: LockPlayerActivity) {
        opening = false
        if (page !== activity) page?.leave()
        page = activity
        if (isLit()) screenOn()
    }

    fun closed(activity: LockPlayerActivity) {
        if (page !== activity) return
        page = null
        main.removeCallbacks(checkPage)
    }

    /** Everything the page needs for its first picture. */
    fun everything(): Map<String, Any?> = shown + ("awake" to (isLit() && isLocked()))

    fun command(arguments: Any?) {
        channel?.invokeMethod("command", arguments)
    }

    fun isLocked(): Boolean =
        context?.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked == true

    private fun isLit(): Boolean =
        context?.getSystemService(PowerManager::class.java)?.isInteractive != false

    /** Android 10 lets no app open a page by itself without this permission. */
    private fun isAllowed(context: Context) =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Settings.canDrawOverlays(context)

    /** Opens Android's [page] about the app, on top of it so that Back returns. */
    private fun open(context: Context, page: String) {
        val intent = Intent(page, Uri.fromParts("package", context.packageName, null))
        val from = window?.get()?.takeUnless { it.isFinishing || it.isDestroyed }
        try {
            if (from != null) {
                from.startActivity(intent)
            } else {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
        } catch (error: RuntimeException) {
            Log.w("Mornye", "No settings page for $page", error)
        }
    }

    private fun listen(on: Boolean) {
        val app = context ?: return
        if (on == (receiver != null)) return
        receiver?.let {
            runCatching { app.unregisterReceiver(it) }
            receiver = null
            return
        }
        val created = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> {
                        main.removeCallbacks(checkPage)
                        page?.show(mapOf("awake" to false))
                        review()
                    }
                    Intent.ACTION_SCREEN_ON -> screenOn()
                    Intent.ACTION_USER_PRESENT -> unlocked()
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            // USER_PRESENT comes from System UI's own uid. Only the system can send these.
            app.registerReceiver(created, filter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            app.registerReceiver(created, filter)
        }
        receiver = created
    }
}
