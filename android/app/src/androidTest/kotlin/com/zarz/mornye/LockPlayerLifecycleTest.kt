package com.zarz.mornye

import android.app.KeyguardManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.Settings
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LockPlayerLifecycleTest {
    /** Opt in only on a disposable emulator with swipe lock and the overlay permission. */
    @Test
    fun immediateWakeShowsThePlayingSong() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        val args = InstrumentationRegistry.getArguments()
        assumeTrue(args.getString("lockWake") == "true")
        assumeTrue(Build.MODEL.startsWith("sdk_gphone") && !keyguard.isDeviceSecure)
        assertTrue(Settings.canDrawOverlays(context))
        assertFalse(keyguard.isKeyguardLocked)
        fun key(name: String) {
            val output = instrumentation.uiAutomation.executeShellCommand("input keyevent KEYCODE_$name")
            ParcelFileDescriptor.AutoCloseInputStream(output).use {
                assertTrue("Could not send $name", it.readBytes().isEmpty())
            }
        }

        val monitor = instrumentation.addMonitor(LockPlayerActivity::class.java.name, null, false)
        lateinit var host: FlutterEngine
        try {
            instrumentation.runOnMainSync {
                host = FlutterEngine(context, flutterRendererShellArgs(), false)
                LockPlayer.attach(context, host)
                LockPlayer.take("look", mapOf("enabled" to true, "style" to "cover"))
                LockPlayer.take(
                    "state",
                    mapOf("playing" to true, "song" to mapOf("id" to "1", "title" to "Song")),
                )
            }
            // Vary how long the song has played, never the interval between keys.
            val playing = args.getString("playingMs")?.toLongOrNull() ?: 4000L
            SystemClock.sleep(playing.coerceIn(0, 10000))
            val start = SystemClock.elapsedRealtime()
            key("SLEEP")
            val wake = SystemClock.elapsedRealtime()
            key("WAKEUP")
            val page = instrumentation.waitForMonitorWithTimeout(monitor, 5000) as? LockPlayerActivity
                ?: error("No lock player after wake")
            var painted = false
            while (!painted && SystemClock.elapsedRealtime() - wake < 5000) {
                instrumentation.runOnMainSync {
                    val view = page.findViewById<FlutterView>(FlutterActivity.FLUTTER_VIEW_ID)
                    painted = page.ready && view?.hasRenderedFirstFrame() == true && !page.isFinishing
                }
                if (!painted) SystemClock.sleep(10)
            }
            assertTrue("No first frame from the lock player", painted)
            assertTrue("The system keyguard must still be locked", keyguard.isKeyguardLocked)
            val frame = SystemClock.elapsedRealtime()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                // Only the test dismisses the emulator's swipe lock. The player
                // must leave on USER_PRESENT, even when it was already warm.
                instrumentation.runOnMainSync {
                    assertTrue(page.painted)
                    keyguard.requestDismissKeyguard(page, null)
                }
                var left = false
                while (!left && SystemClock.elapsedRealtime() - frame < 5000) {
                    instrumentation.runOnMainSync {
                        left = !keyguard.isKeyguardLocked && (page.isFinishing || page.isDestroyed)
                    }
                    if (!left) SystemClock.sleep(25)
                }
                assertTrue("Lock player remained over the unlocked phone", left)
            }
            instrumentation.sendStatus(0, Bundle().apply {
                putLong("sleepToWakeMs", wake - start)
                putLong("wakeToFrameMs", frame - wake)
            })
        } finally {
            instrumentation.removeMonitor(monitor)
            instrumentation.runOnMainSync { host.destroy() }
            key("WAKEUP")
        }
    }

    @Test
    fun unlockingDoesNotSendTaskRemovalToRunningServices() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val activity = instrumentation.startActivitySync(
            Intent(context, LockPlayerActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as LockPlayerActivity

        // Android broadcasts task removal to the package's started services.
        // Link reports it without needing audio, a network peer or a real DAC.
        val ready = CountDownLatch(1)
        val ended = CountDownLatch(1)
        val host = LinkConnectionService.Host("Lock test", ready::countDown, ended::countDown)
        try {
            instrumentation.runOnMainSync { LinkConnectionService.startHosting(context, host) }
            assertTrue("Service did not start", ready.await(5, TimeUnit.SECONDS))
            instrumentation.runOnMainSync {
                activity.leave()
                activity.leave() // A keyguard callback may follow USER_PRESENT.
                assertTrue(activity.isFinishing)
            }
            instrumentation.waitForIdleSync()
            assertFalse("Unlock removed a task", ended.await(1, TimeUnit.SECONDS))
        } finally {
            instrumentation.runOnMainSync {
                LinkConnectionService.stopHosting(context, host)
                if (!activity.isFinishing && !activity.isDestroyed) activity.finish()
            }
        }
    }
}
