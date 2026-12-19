package com.zarz.mornye

import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import com.discord.socialsdk.rpc.IDiscordRpcCallback
import com.discord.socialsdk.rpc.IDiscordRpcConnection
import com.discord.socialsdk.rpc.IDiscordRpcService
import io.flutter.embedding.android.FlutterFragmentActivity
import java.util.IdentityHashMap

/**
 * Social SDK 1.10 posts RPCs to the main looper even when called from a worker.
 * Give it a local service at its activity binding boundary. Android still owns
 * the actual Discord binding, including process death and reconnection.
 */
abstract class DiscordRpcActivity : FlutterFragmentActivity() {
    private val bindings = IdentityHashMap<ServiceConnection, DiscordRpcBinding>()

    override fun bindService(service: Intent, conn: ServiceConnection, flags: Int): Boolean {
        if (service.action != IDiscordRpcService.DESCRIPTOR || service.`package` != "com.discord") {
            return super.bindService(service, conn, flags)
        }
        val binding = bindings[conn] ?: DiscordRpcBinding(conn)
        val bound = super.bindService(service, binding, flags)
        if (bound) {
            bindings[conn] = binding
        } else {
            // The SDK only unbinds successful binds. Android also registers
            // the dispatcher when no matching service is found.
            bindings.remove(conn)
            release(binding)
        }
        return bound
    }

    override fun unbindService(conn: ServiceConnection) {
        val binding = bindings.remove(conn) ?: return super.unbindService(conn)
        release(binding)
    }

    private fun release(binding: DiscordRpcBinding) {
        binding.close()
        try {
            super.unbindService(binding)
        } catch (_: IllegalArgumentException) {
            // The activity may already have lost its binding.
        }
    }

    override fun onDestroy() {
        bindings.values.forEach(::release)
        bindings.clear()
        super.onDestroy()
    }
}

internal class DiscordRpcBinding(
    private val sdk: ServiceConnection,
    private val timeoutMs: Long = 20_000L,
) : ServiceConnection {
    private var session: DiscordRpcSession? = null

    override fun onServiceConnected(name: ComponentName, service: IBinder) {
        close()
        val remote = IDiscordRpcService.Stub.asInterface(service)
        sdk.onServiceConnected(name, object : IDiscordRpcService.Stub() {
            override fun connect(
                applicationId: Long,
                version: String,
                callback: IDiscordRpcCallback,
            ): IDiscordRpcConnection {
                close()
                return DiscordRpcSession(remote, applicationId, version, callback, timeoutMs)
                    .also { session = it }
            }
        })
    }

    override fun onServiceDisconnected(name: ComponentName) {
        close()
        sdk.onServiceDisconnected(name)
    }

    override fun onBindingDied(name: ComponentName) {
        // Android may have already delivered onServiceDisconnected.
        if (session != null) onServiceDisconnected(name)
    }

    override fun onNullBinding(name: ComponentName) = onServiceDisconnected(name)

    fun close() {
        session?.disconnect()
        session = null
    }
}
