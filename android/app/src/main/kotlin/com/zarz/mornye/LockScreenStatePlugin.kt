package com.zarz.mornye

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel

/**
 * Tells Dart whether the lock screen is showing (the screen is on and the
 * keyguard is up) and whether the screen is currently interactive. Lyrics on
 * the lock screen and home widget follow these signals so widget updates pause
 * while the screen is off. The receiver is only registered while Dart listens.
 */
class LockScreenStatePlugin : FlutterPlugin {
    private lateinit var lockScreenChannel: EventChannel
    private lateinit var screenInteractiveChannel: EventChannel
    private lateinit var context: Context
    private var lockScreenSink: EventChannel.EventSink? = null
    private var screenInteractiveSink: EventChannel.EventSink? = null
    private var receiver: BroadcastReceiver? = null
    private var showing: Boolean? = null
    private var interactive: Boolean? = null

    private val lockScreenHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            lockScreenSink = events
            showing = null
            ensureReceiver()
            publishLockScreen()
        }

        override fun onCancel(arguments: Any?) {
            lockScreenSink = null
            showing = null
            maybeUnregisterReceiver()
        }
    }

    private val screenInteractiveHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            screenInteractiveSink = events
            interactive = null
            ensureReceiver()
            publishScreenInteractive()
        }

        override fun onCancel(arguments: Any?) {
            screenInteractiveSink = null
            interactive = null
            maybeUnregisterReceiver()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        lockScreenChannel = EventChannel(binding.binaryMessenger, "com.zarz.mornye/lock_screen")
        lockScreenChannel.setStreamHandler(lockScreenHandler)
        screenInteractiveChannel =
            EventChannel(binding.binaryMessenger, "com.zarz.mornye/screen_interactive")
        screenInteractiveChannel.setStreamHandler(screenInteractiveHandler)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        lockScreenChannel.setStreamHandler(null)
        screenInteractiveChannel.setStreamHandler(null)
        lockScreenSink = null
        screenInteractiveSink = null
        showing = null
        interactive = null
        maybeUnregisterReceiver()
    }

    private fun ensureReceiver() {
        if (receiver != null) return
        val created = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    // The keyguard can still report itself locked while
                    // it animates away, so an unlock is taken as given.
                    Intent.ACTION_USER_PRESENT -> {
                        publishLockScreen(false)
                        publishScreenInteractive(true)
                    }
                    Intent.ACTION_SCREEN_OFF -> {
                        publishLockScreen(false)
                        publishScreenInteractive(false)
                    }
                    Intent.ACTION_SCREEN_ON -> {
                        publishScreenInteractive(true)
                        publishLockScreen()
                    }
                    else -> {
                        publishScreenInteractive()
                        publishLockScreen()
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            // System UI sends USER_PRESENT from its own app uid, which a
            // not-exported receiver never gets. All three actions are
            // protected broadcasts that no other app can send.
            context.registerReceiver(created, filter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(created, filter)
        }
        receiver = created
    }

    private fun maybeUnregisterReceiver() {
        if (lockScreenSink != null || screenInteractiveSink != null) return
        receiver?.let { runCatching { context.unregisterReceiver(it) } }
        receiver = null
    }

    private fun publishLockScreen(now: Boolean = currentlyShowing()) {
        val sink = lockScreenSink ?: return
        if (now == showing) return
        showing = now
        sink.success(now)
    }

    private fun publishScreenInteractive(now: Boolean = currentlyInteractive()) {
        val sink = screenInteractiveSink ?: return
        if (now == interactive) return
        interactive = now
        sink.success(now)
    }

    private fun currentlyInteractive(): Boolean {
        val power = context.getSystemService(PowerManager::class.java)
        return power?.isInteractive != false
    }

    private fun currentlyShowing(): Boolean {
        val power = context.getSystemService(PowerManager::class.java)
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        return power?.isInteractive == true && keyguard?.isKeyguardLocked == true
    }
}
