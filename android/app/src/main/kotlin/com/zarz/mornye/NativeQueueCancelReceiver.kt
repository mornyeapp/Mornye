package com.zarz.mornye

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import androidx.core.content.ContextCompat

/** A running native queue can accept Cancel even during Flutter surface teardown. */
internal class NativeQueueCancelReceiver(
    private val context: Context,
    private val enqueue: (String) -> Unit,
) : BroadcastReceiver() {
    private val thread = HandlerThread("Mornye-download-controls")

    fun register() {
        thread.start()
        try {
            ContextCompat.registerReceiver(
                context,
                this,
                IntentFilter(ACTION).apply { addDataScheme(SCHEME) },
                null,
                Handler(thread.looper),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        } catch (e: RuntimeException) {
            thread.quitSafely()
            throw e
        }
    }

    fun close() {
        try {
            context.unregisterReceiver(this)
        } finally {
            thread.quitSafely()
        }
    }

    fun button(runId: String): PendingIntent {
        // Extras alone would let a previous notification target a replacement run.
        val intent = Intent(ACTION, Uri.fromParts(SCHEME, runId, null))
            .setPackage(context.packageName)
            .addFlags(Intent.FLAG_RECEIVER_REGISTERED_ONLY)
        return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION || intent.scheme != SCHEME) return
        val runId = intent.data?.schemeSpecificPart ?: return
        // The foreground service owns the work. Never hold the broadcast
        // open for Dart, native I/O or the queue command dispatcher.
        if (runId.isNotBlank()) enqueue(runId)
    }

    private companion object {
        const val ACTION = "com.zarz.mornye.action.CANCEL_RUNNING_DOWNLOADS"
        const val SCHEME = "mornye-download-run"
    }
}
