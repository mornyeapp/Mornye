package com.zarz.mornye

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = 35)
class BackgroundWorkServiceTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val kind = "timeout_test"

    @Test
    fun lastWorkStopsEvenWhenProgressNotificationsAreBlocked() = withService {
        val release = CountDownLatch(1)
        val entered = CountDownLatch(1)
        val worker = Thread.getAllStackTraces().keys.filterIsInstance<HandlerThread>()
            .single { it.name == "Mornye-work-notifications" }
        Handler(worker.looper).post {
            entered.countDown()
            release.await(10, TimeUnit.SECONDS)
        }
        try {
            assertTrue(entered.await(2, TimeUnit.SECONDS))
            assertTrue(BackgroundWorkService.start(context, "other_work", "Other work", ""))
            BackgroundWorkService.stop("other_work")
            assertTrue(runningService()?.foreground == true)
            BackgroundWorkService.stop(kind)
            awaitState { runningService() == null }
        } finally {
            release.countDown()
            BackgroundWorkService.stop("other_work")
        }
    }

    @Test
    fun systemTimeoutRetiresWorkAndIgnoresLateProgress() {
        // Run on a disposable emulator with data_sync_fgs_timeout_duration set to 4000 ms.
        assumeTrue(InstrumentationRegistry.getArguments().getString("short_fgs_timeout") == "true")
        withService {
            awaitState(12_000) { !BackgroundWorkService.isActive(kind) && runningService() == null }
            assertFalse(BackgroundWorkService.update(kind, "Late update", "", 90))
            // A new intent may be accepted before Android checks the quota
            // during promotion. Neither path should leave a lease behind.
            BackgroundWorkService.start(context, kind, "Retry in background", "")
            awaitState { !BackgroundWorkService.isActive(kind) && runningService() == null }
            // Bringing the app back to the foreground restores its allowance.
            val activity = instrumentation.startActivitySync(
                Intent(context, MornyeActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            try {
                assertTrue(BackgroundWorkService.start(context, kind, "Work after returning", ""))
                awaitState { runningService()?.foreground == true }
            } finally {
                BackgroundWorkService.stop(kind)
                instrumentation.runOnMainSync { activity.finish() }
            }
        }
    }

    private fun withService(check: () -> Unit) {
        assertTrue("Another background task is running", runningService() == null)
        instrumentation.uiAutomation.adoptShellPermissionIdentity(
            "android.permission.START_FOREGROUND_SERVICES_FROM_BACKGROUND",
        )
        try {
            assertTrue(BackgroundWorkService.start(context, kind, "Background work test", ""))
            awaitState { runningService()?.foreground == true }
            check()
        } finally {
            BackgroundWorkService.stop(kind)
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    @Suppress("DEPRECATION")
    private fun runningService(): ActivityManager.RunningServiceInfo? {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        return manager.getRunningServices(Int.MAX_VALUE).firstOrNull {
            it.service.className == BackgroundWorkService::class.java.name
        }
    }

    private fun awaitState(timeoutMs: Long = 3_000, condition: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        while (!condition() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(20)
        assertTrue("Background work service did not reach the expected state", condition())
    }
}
