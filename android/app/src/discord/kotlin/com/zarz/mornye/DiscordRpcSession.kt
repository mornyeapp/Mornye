package com.zarz.mornye

import android.os.Handler
import android.os.Looper
import android.os.RemoteException
import com.discord.socialsdk.rpc.IDiscordRpcCallback
import com.discord.socialsdk.rpc.IDiscordRpcConnection
import com.discord.socialsdk.rpc.IDiscordRpcService
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** The SDK calls this local stub on main. Only the worker touches the remote connection. */
internal class DiscordRpcSession(
    service: IDiscordRpcService,
    applicationId: Long,
    version: String,
    callback: IDiscordRpcCallback,
    private val timeoutMs: Long,
) : IDiscordRpcConnection.Stub() {
    private var listener: IDiscordRpcCallback? = callback
    private var remote: IDiscordRpcConnection? = null
    @Volatile private var aborted = false

    private val inbound = object : IDiscordRpcCallback.Stub() {
        override fun onFrame(frame: String) {
            main.post { listener?.onFrame(frame) }
        }

        override fun onClose(code: Int, reason: String?) {
            main.post { fail(code, reason) }
        }
    }

    init {
        submit {
            remote = service.connect(applicationId, version, inbound)
                ?: throw RemoteException("Discord rejected the handshake")
        }
    }

    override fun sendFrame(frame: String) {
        if (listener != null) submit { remote?.sendFrame(frame) }
    }

    override fun disconnect() {
        if (listener == null) return
        // Ignore late callbacks immediately, but drain the last clear before closing.
        listener = null
        submit { disconnectRemote() }
    }

    private fun fail(code: Int, reason: String?) {
        aborted = true
        val target = listener ?: return
        listener = null
        target.onClose(code, reason)
    }

    private fun submit(operation: () -> Unit) {
        if (aborted) return
        val deadline = Runnable { fail(ABNORMAL_CLOSE, "Discord RPC timed out") }
        main.postDelayed(deadline, timeoutMs)
        try {
            worker.execute {
                try {
                    if (!aborted) operation()
                } catch (_: Exception) {
                    aborted = true
                    main.post { fail(ABNORMAL_CLOSE, "Discord RPC failed") }
                } finally {
                    main.removeCallbacks(deadline)
                    if (aborted) disconnectRemote()
                }
            }
        } catch (_: RejectedExecutionException) {
            main.removeCallbacks(deadline)
            aborted = true
            main.post { fail(ABNORMAL_CLOSE, "Discord RPC busy") }
        }
    }

    private fun disconnectRemote() {
        val connection = remote ?: return
        remote = null
        try {
            connection.disconnect()
        } catch (_: Exception) {
            // The remote service may already be gone.
        }
    }

    private companion object {
        const val ABNORMAL_CLOSE = 1006
        val main = Handler(Looper.getMainLooper())

        // Binder calls cannot be cancelled. Bound both threads and queued work
        // across reconnects, and never run a rejected RPC on the calling thread.
        val worker = ThreadPoolExecutor(
            1, 1, 30L, TimeUnit.SECONDS, ArrayBlockingQueue(16),
            { task -> Thread(task, "Mornye-Discord-RPC") },
        ).apply { allowCoreThreadTimeOut(true) }
    }
}
