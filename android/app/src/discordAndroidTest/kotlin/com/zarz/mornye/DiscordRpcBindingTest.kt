package com.zarz.mornye

import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.IInterface
import android.os.Looper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.discord.socialsdk.rpc.IDiscordRpcCallback
import com.discord.socialsdk.rpc.IDiscordRpcConnection
import com.discord.socialsdk.rpc.IDiscordRpcService
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DiscordRpcBindingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val main = Handler(Looper.getMainLooper())
    private val name = ComponentName("com.discord", "TestService")
    private val events = LinkedBlockingQueue<String>()
    private val callbacks = LinkedBlockingQueue<String>()
    private val release = CountDownLatch(1)
    private lateinit var connection: IDiscordRpcConnection
    private lateinit var inbound: IDiscordRpcCallback

    // Use the SDK's actual synchronous AIDL proxies, even for a local test peer.
    private val peer = object : IDiscordRpcService.Stub() {
        override fun queryLocalInterface(descriptor: String): IInterface? = null

        override fun connect(
            applicationId: Long,
            version: String,
            callback: IDiscordRpcCallback,
        ): IDiscordRpcConnection {
            inbound = callback
            record("connect")
            return object : IDiscordRpcConnection.Stub() {
                override fun queryLocalInterface(descriptor: String): IInterface? = null

                override fun sendFrame(frame: String) {
                    record(frame)
                    if (frame == "slow") release.await(5, TimeUnit.SECONDS)
                    callback.onFrame(frame)
                }

                override fun disconnect() = record("disconnect")
            }
        }
    }

    private fun record(event: String) {
        events.add(if (Looper.myLooper() == Looper.getMainLooper()) "main:$event" else event)
    }

    private val client = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, service: IBinder) {
            connection = IDiscordRpcService.Stub.asInterface(service).connect(
                1L, "1",
                object : IDiscordRpcCallback.Stub() {
                    override fun onFrame(frame: String) { callbacks.add(frame) }
                    override fun onClose(code: Int, reason: String?) { callbacks.add("closed:$code") }
                },
            )
        }

        override fun onServiceDisconnected(name: ComponentName) { callbacks.add("lost") }
    }

    @Test
    fun activityWrapsOnlyTheDiscordServiceAndUnbindsTheSameConnection() {
        val context = object : ContextWrapper(instrumentation.targetContext) {
            var bound: ServiceConnection? = null

            override fun bindService(service: Intent, conn: ServiceConnection, flags: Int): Boolean {
                bound = conn
                return true
            }

            override fun unbindService(conn: ServiceConnection) {
                assertSame(bound, conn)
                bound = null
            }
        }
        instrumentation.runOnMainSync {
            val host = object : DiscordRpcActivity() {
                init { attachBaseContext(context) }
            }
            val intent = Intent("com.discord.socialsdk.rpc.IDiscordRpcService")
            host.bindService(intent.setPackage("com.discord"), client, Context.BIND_AUTO_CREATE)
            assertTrue(context.bound is DiscordRpcBinding)
            host.unbindService(client)
            assertNull(context.bound)
            host.bindService(intent.setPackage("another.package"), client, Context.BIND_AUTO_CREATE)
            assertSame(client, context.bound)
            host.unbindService(client)
            host.bindService(Intent("other").setPackage("com.discord"), client, Context.BIND_AUTO_CREATE)
            assertSame(client, context.bound)
            host.unbindService(client)
        }
    }

    @Test
    fun stalledSendLeavesMainResponsiveAndPreservesOrder() {
        val binding = DiscordRpcBinding(client)
        val ping = CountDownLatch(1)
        try {
            main.post {
                binding.onServiceConnected(name, peer)
                connection.sendFrame("slow")
                connection.sendFrame("next")
            }
            assertEquals("connect", events.poll(2, TimeUnit.SECONDS))
            assertEquals("slow", events.poll(2, TimeUnit.SECONDS))
            main.post { ping.countDown() }
            assertTrue(ping.await(1, TimeUnit.SECONDS))
            assertTrue(events.isEmpty())
        } finally {
            release.countDown()
        }
        assertEquals("next", events.poll(2, TimeUnit.SECONDS))
        assertEquals("slow", callbacks.poll(2, TimeUnit.SECONDS))
        assertEquals("next", callbacks.poll(2, TimeUnit.SECONDS))
        instrumentation.runOnMainSync {
            connection.sendFrame("clear")
            connection.disconnect()
            binding.close()
        }
        assertEquals("clear", events.poll(2, TimeUnit.SECONDS))
        assertEquals("disconnect", events.poll(2, TimeUnit.SECONDS))
        instrumentation.waitForIdleSync()
        assertTrue(callbacks.isEmpty())
    }

    @Test
    fun fullQueueFailsOnceWithoutCallingDiscordOnMain() {
        val binding = DiscordRpcBinding(client)
        try {
            instrumentation.runOnMainSync {
                binding.onServiceConnected(name, peer)
                connection.sendFrame("slow")
            }
            assertEquals("connect", events.poll(2, TimeUnit.SECONDS))
            assertEquals("slow", events.poll(2, TimeUnit.SECONDS))
            instrumentation.runOnMainSync {
                repeat(64) { connection.sendFrame("queued") }
            }
            assertEquals("closed:1006", callbacks.poll(2, TimeUnit.SECONDS))
            assertTrue(events.isEmpty())
        } finally {
            release.countDown()
        }
        assertEquals("disconnect", events.poll(2, TimeUnit.SECONDS))
        instrumentation.waitForIdleSync()
        assertTrue(callbacks.isEmpty())
        assertTrue(events.isEmpty())
    }

    @Test
    fun timeoutDropsPendingFramesAndLateRepliesAndAllowsReconnect() {
        val binding = DiscordRpcBinding(client, timeoutMs = 350)
        try {
            instrumentation.runOnMainSync {
                binding.onServiceConnected(name, peer)
                connection.sendFrame("slow")
                connection.sendFrame("stale")
            }
            assertEquals("connect", events.poll(2, TimeUnit.SECONDS))
            assertEquals("slow", events.poll(2, TimeUnit.SECONDS))
            assertEquals("closed:1006", callbacks.poll(2, TimeUnit.SECONDS))
            instrumentation.runOnMainSync { connection.sendFrame("ignored") }
        } finally {
            release.countDown()
        }
        assertEquals("disconnect", events.poll(2, TimeUnit.SECONDS))
        instrumentation.runOnMainSync {
            binding.onServiceConnected(name, peer)
            connection.sendFrame("fresh")
        }
        assertEquals("connect", events.poll(2, TimeUnit.SECONDS))
        assertEquals("fresh", events.poll(2, TimeUnit.SECONDS))
        assertEquals("fresh", callbacks.poll(2, TimeUnit.SECONDS))
        instrumentation.runOnMainSync { binding.onServiceDisconnected(name) }
        assertEquals("disconnect", events.poll(2, TimeUnit.SECONDS))
        assertEquals("lost", callbacks.poll(2, TimeUnit.SECONDS))
        inbound.onFrame("late")
        inbound.onClose(1006, "late")
        instrumentation.waitForIdleSync()
        assertTrue(callbacks.isEmpty())
    }
}
