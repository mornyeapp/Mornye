package com.zarz.mornye

import android.os.Handler
import android.os.Looper
import com.mornye.backend.LinkBridge
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Carries the `link*` calls and events of the phone's own Mornye Link server
 * (`LinkBridge`), used while "Share with other phones" is on. Belongs to the
 * shared engine, like Cast, so the server keeps answering while the app
 * plays without an Activity. Dart decides when it runs.
 */
internal class LinkHostPlugin : FlutterPlugin, EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private lateinit var hosting: EventChannel
    private var host: LinkConnectionService.Host? = null
    private val mainThread = Handler(Looper.getMainLooper())
    // A slow catalog load or server start must not hold back the replies
    // other phones are waiting for.
    private val workers = Executors.newFixedThreadPool(4) { Thread(it, "MornyeLinkHost") }
    private val bridge = lazy { LinkBridge() }
    @Volatile private var sink: EventChannel.EventSink? = null
    @Volatile private var pump: Thread? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods = MethodChannel(binding.binaryMessenger, "com.zarz.mornye/link")
        events = EventChannel(binding.binaryMessenger, "com.zarz.mornye/link/events")
        hosting = EventChannel(binding.binaryMessenger, "com.zarz.mornye/link/hosting")
        methods.setMethodCallHandler(::handle)
        events.setStreamHandler(this)
        val context = binding.applicationContext
        hosting.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                val owner = LinkConnectionService.Host(
                    label = arguments as? String ?: "Mornye Link",
                    ready = { events.success(true) },
                    ended = { events.endOfStream() },
                )
                host = owner
                LinkConnectionService.startHosting(context, owner)
            }

            override fun onCancel(arguments: Any?) {
                host?.let { LinkConnectionService.stopHosting(context, it) }
                host = null
            }
        })
    }

    /** The method is the `link*` name; the arguments are its JSON text. */
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "linkSetHostAwake") {
            host?.let { LinkConnectionService.setHostAwake(it, call.arguments == true) }
            result.success(null)
            return
        }
        val arguments = call.arguments as? String ?: "{}"
        workers.execute {
            val reply = runCatching { bridge.value.call(call.method, arguments) }
            mainThread.post {
                if (sink != null && pump == null && bridge.isInitialized()) {
                    startPump()
                }
                reply.fold(
                    { result.success(it) },
                    { result.error("LINK_HOST", it.message, null) },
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
        }, "MornyeLinkEvents").apply {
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
        hosting.setStreamHandler(null)
        host?.let { LinkConnectionService.stopHosting(binding.applicationContext, it) }
        host = null
        sink = null
        pump = null
        workers.execute {
            if (bridge.isInitialized()) {
                runCatching { bridge.value.call("linkStop", "{}") }
                bridge.value.close()
            }
        }
        workers.shutdown()
    }
}
