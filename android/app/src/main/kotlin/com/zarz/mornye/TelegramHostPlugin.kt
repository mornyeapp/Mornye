package com.zarz.mornye

import android.os.Handler
import android.os.Looper
import com.mornye.backend.TelegramBridge
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Carries the `telegram*` calls and progress events of Telegram library sync
 * (`TelegramBridge`, crates/telegram). Belongs to the shared engine, like Link,
 * so a running sync is not tied to an Activity. Dart decides when it runs.
 */
internal class TelegramHostPlugin : FlutterPlugin, EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private val mainThread = Handler(Looper.getMainLooper())
    // Sign-in steps wait on the network; keep them off the main thread.
    private val workers = Executors.newFixedThreadPool(2) { Thread(it, "MornyeTelegramHost") }
    private val bridge = lazy { TelegramBridge() }
    @Volatile private var sink: EventChannel.EventSink? = null
    @Volatile private var pump: Thread? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods = MethodChannel(binding.binaryMessenger, "com.zarz.mornye/telegram")
        events = EventChannel(binding.binaryMessenger, "com.zarz.mornye/telegram/events")
        methods.setMethodCallHandler(::handle)
        events.setStreamHandler(this)
    }

    /** The method is the `telegram*` name; the arguments are its JSON text. */
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? String ?: "{}"
        workers.execute {
            val reply = runCatching { bridge.value.call(call.method, arguments) }
            mainThread.post {
                if (sink != null && pump == null && bridge.isInitialized()) {
                    startPump()
                }
                reply.fold(
                    { result.success(it) },
                    { result.error("TELEGRAM_HOST", it.message, null) },
                )
            }
        }
    }

    private fun startPump() {
        if (pump != null || !bridge.isInitialized()) return
        pump = Thread({
            val current = Thread.currentThread()
            while (pump === current) {
                val event = try {
                    bridge.value.nextEvent(1_000UL)
                } catch (error: Exception) {
                    // Only a closed bridge throws; the engine is going away.
                    break
                }
                if (event != null) mainThread.post { this.sink?.success(event) }
            }
        }, "MornyeTelegramEvents").apply {
            isDaemon = true
            start()
        }
    }

    /** Each event is the JSON text `{"method","arguments"}`. */
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        this.sink = sink
        if (bridge.isInitialized()) {
            startPump()
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        pump = null
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
        pump = null
        workers.execute {
            if (bridge.isInitialized()) {
                runCatching { bridge.value.call("telegramCancelSync", "{}") }
                bridge.value.close()
            }
        }
        workers.shutdown()
    }
}
