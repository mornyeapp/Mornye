package com.zarz.mornye

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** SAF providers may reject reopening /proc/self/fd. Keep the original descriptor for each stream. */
internal class DlnaDocuments(private val context: Context) {
    private var next = 0L
    private val inputs = mutableMapOf<Long, ParcelFileDescriptor.AutoCloseInputStream>()

    @Synchronized
    fun open(uri: String): Map<String, Long> {
        require(uri.startsWith("content://") && inputs.size < 12)
        val fd = checkNotNull(context.contentResolver.openFileDescriptor(Uri.parse(uri), "r"))
        try {
            val size = fd.statSize
            require(size > 0)
            val id = ++next
            inputs[id] = ParcelFileDescriptor.AutoCloseInputStream(fd)
            return mapOf("id" to id, "size" to size)
        } catch (error: Exception) {
            fd.close()
            throw error
        }
    }

    @Synchronized
    fun read(id: Long, offset: Long, count: Int): ByteArray {
        require(offset >= 0 && count in 1..262144)
        val input = checkNotNull(inputs[id])
        input.channel.position(offset)
        val data = ByteArray(count)
        val n = input.read(data)
        return if (n == count) data else data.copyOf(n.coerceAtLeast(0))
    }

    @Synchronized
    fun close(id: Long) {
        inputs.remove(id)?.close()
    }

    @Synchronized
    fun closeAll() {
        inputs.values.forEach { runCatching { it.close() } }
        inputs.clear()
    }
}

internal class DlnaHostPlugin : FlutterPlugin {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var files: MethodChannel
    private lateinit var documents: DlnaDocuments
    private var pending: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        documents = DlnaDocuments(context)
        val messenger = binding.binaryMessenger
        channel = MethodChannel(messenger, "com.zarz.mornye/dlna")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (DlnaService.owner != null || DlnaService.running != null) {
                        result.error("busy", null, null)
                        return@setMethodCallHandler
                    }
                    pending = result
                    DlnaService.owner = this
                    try {
                        val intent = Intent(context, DlnaService::class.java)
                            .putExtra("message", call.argument<String>("message"))
                            .putExtra("stop", call.argument<String>("stop"))
                        ContextCompat.startForegroundService(context, intent)
                    } catch (_: Exception) {
                        DlnaService.owner = null
                        failed("startup")
                    }
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        files = MethodChannel(
            messenger, "com.zarz.mornye/dlna_files", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        )
        files.setMethodCallHandler { call, result ->
            try {
                fun number(key: String) = checkNotNull(call.argument<Number>(key)).toLong()
                when (call.method) {
                    "open" -> result.success(documents.open(checkNotNull(call.argument<String>("uri"))))
                    "read" -> result.success(documents.read(number("id"), number("offset"), number("count").toInt()))
                    "close" -> {
                        documents.close(number("id"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("unavailable", null, null)
            }
        }
    }

    fun ready(address: String, prefix: Int) {
        pending?.success(mapOf("address" to address, "prefix" to prefix))
        pending = null
    }

    fun failed(code: String) {
        pending?.error(code, null, null)
        pending = null
    }

    fun stopped() {
        failed("stopped")
        documents.closeAll()
        channel.invokeMethod("stopped", null)
    }

    private fun stop() {
        if (DlnaService.owner !== this) return
        DlnaService.owner = null
        DlnaService.running?.stopSelf()
        failed("stopped")
        documents.closeAll()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stop()
        files.setMethodCallHandler(null)
        channel.setMethodCallHandler(null)
    }
}
