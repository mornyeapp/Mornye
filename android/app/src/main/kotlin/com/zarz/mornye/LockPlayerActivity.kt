package com.zarz.mornye

import android.app.KeyguardManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.videoplayer.VideoPlayerPlugin

/** The player over the lock screen, drawn by `lib/lock_screen_main.dart`. */
class LockPlayerActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** Whether the page has asked for its first picture. */
    internal var ready = false
        private set

    internal var painted = false
        private set

    override fun getDartEntrypointFunctionName() = LOCK_PLAYER_ENTRY

    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        if (isFinishing) null else LockPlayer.takeStandby()

    override fun shouldDestroyEngineWithHost() = true

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        painted = true
    }

    override fun getInitialRoute() = "/"

    override fun shouldHandleDeeplinking() = false

    override fun getFlutterShellArgs(): FlutterShellArgs =
        super.getFlutterShellArgs().also { args -> flutterRendererShellArgs().forEach(args::add) }

    override fun onCreate(savedInstanceState: Bundle?) {
        // After an update Android brings the page back with no app to tell it what plays. It
        // would stay empty, and keep the next one from opening.
        if (!LockPlayer.canOpen()) {
            finish()
            return super.onCreate(savedInstanceState)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
        // A phone's lock screen stays upright; a tablet's turns.
        requestedOrientation = if (resources.configuration.smallestScreenWidthDp < 600) {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        } else {
            ActivityInfo.SCREEN_ORIENTATION_FULL_USER
        }
        LockPlayer.opened(this)
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
        askFastestMode()
    }

    // Without super, which would give this engine every plugin of the app.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        if (isFinishing) return
        flutterEngine.plugins.add(VideoPlayerPlugin())
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/lock_page").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        ready = true
                        show(LockPlayer.everything())
                    }
                    "command" -> LockPlayer.command(call.arguments)
                    "unlock" -> unlock()
                    "aside" -> leave()
                    // The app opens where its lock screens are chosen.
                    "customize" -> unlock {
                        applicationContext.startActivity(appActionIntent(this, AppActionBridge.PAGE_LOCK_LOOK))
                    }
                }
                result.success(null)
            }
        }
        flutterEngine.dartExecutor.binaryMessenger.disableBufferingIncomingMessages()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        ready = false
    }

    override fun onDestroy() {
        LockPlayer.closed(this)
        super.onDestroy()
    }

    /** Gives the page what changed. */
    internal fun show(changes: Map<String, Any?>) {
        if (ready) channel?.invokeMethod("show", changes)
    }

    /** Goes at once, without the system's animation. */
    internal fun leave() {
        LockPlayer.closed(this)
        if (isFinishing || isDestroyed) return
        // This single-activity task is already excluded from Recents. Removing
        // it explicitly tells audio and Link services the user cleared the app.
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    /** Asks for the phone's own unlocking, then does [then]. */
    private fun unlock(then: () -> Unit = {}) {
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !keyguard.isKeyguardLocked) {
            then()
            return leave()
        }
        keyguard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
            override fun onDismissSucceeded() {
                then()
                leave()
            }

            override fun onDismissCancelled() = settle()

            override fun onDismissError() = settle()
        })
    }

    private fun settle() {
        channel?.invokeMethod("settle", null)
    }

    private fun askFastestMode() {
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay ?: return
        val mode = display.mode ?: return
        val option = { it: android.view.Display.Mode ->
            DisplayModeOption(it.modeId, it.physicalWidth, it.physicalHeight, it.refreshRate)
        }
        val best = fastestMode(option(mode), display.supportedModes.map(option)) ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = best.id }
    }
}
