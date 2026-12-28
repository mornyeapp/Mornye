package com.zarz.mornye

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DownloadServiceStartupTest {
    @Test
    fun progressReplacesThePreparingNoticeAndKeepsBothControls() {
        // A disposable install with notifications enabled. Only report progress,
        // without asking a provider for a song or writing to the music folder.
        assumeTrue(InstrumentationRegistry.getArguments().getString("download_service_startup") == "true")
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val manager = context.getSystemService(NotificationManager::class.java)
        val activity = context.getSystemService(ActivityManager::class.java)
        assertFalse("No existing download may be interrupted", isPresent(activity))
        val pause = context.getString(R.string.download_notification_pause)
        val cancel = context.getString(R.string.download_notification_cancel)
        fun hasNotice(title: String) = manager.activeNotifications.any { entry ->
            val notice = entry.notification
            entry.id == 1001 && notice.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() == title &&
                notice.contentIntent != null && notice.actions?.map { it.title.toString() } == listOf(pause, cancel)
        }
        instrumentation.uiAutomation.adoptShellPermissionIdentity(
            "android.permission.START_FOREGROUND_SERVICES_FROM_BACKGROUND",
        )
        try {
            DownloadService.start(context, "Preparing", "Artist", 1)
            awaitState("Missing preparing notice") { isForeground(activity) && hasNotice("Preparing") }
            DownloadService.updateProgress(
                context, "Song", "Artist", 50, 100, 1, "downloading", RunProgress(0, 1, 50), null,
            )
            awaitState("Missing progress notice") { isForeground(activity) && hasNotice("Song") }
        } finally {
            context.stopService(Intent(context, DownloadService::class.java))
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    @Test
    fun nativeCancelStopsTheQueueWhileFlutterCannotAnswer() {
        // Use a disposable install with notifications enabled. No actual
        // downloads: the worker waits for the first batch from Dart.
        assumeTrue(InstrumentationRegistry.getArguments().getString("download_service_startup") == "true")
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val manager = context.getSystemService(NotificationManager::class.java)
        val activity = context.getSystemService(ActivityManager::class.java)
        assertFalse("No existing download may be interrupted", isPresent(activity))
        val runId = "test-${SystemClock.elapsedRealtime()}"
        val settings = JSONObject().put("run_id", runId).put("preparation_streaming", true)
        val blocked = CountDownLatch(1)
        val release = CountDownLatch(1)
        instrumentation.uiAutomation.adoptShellPermissionIdentity(
            "android.permission.START_FOREGROUND_SERVICES_FROM_BACKGROUND",
        )
        try {
            DownloadService.startNativeQueue(context, "[]", settings.toString())
            val title = context.getString(R.string.download_notification_cancel)
            fun cancelButton() = manager.activeNotifications.firstNotNullOfOrNull { entry ->
                entry.notification.actions?.firstOrNull { it.title.toString() == title }?.actionIntent
            }
            awaitState("Missing native notification") {
                val state = JSONObject(DownloadService.getNativeWorkerSnapshot(context))
                state.optString("run_id") == runId && state.optBoolean("is_running") && cancelButton() != null
            }
            val cancel = checkNotNull(cancelButton())
            Handler(Looper.getMainLooper()).post {
                blocked.countDown()
                release.await(4, TimeUnit.SECONDS)
            }
            assertTrue(blocked.await(2, TimeUnit.SECONDS))
            cancel.send()
            awaitState("Cancel waited for the main thread") {
                val state = JSONObject(DownloadService.getNativeWorkerSnapshot(context))
                state.optString("run_id") == runId && !state.optBoolean("is_running") &&
                    state.optBoolean("cancelled_from_notification")
            }
        } finally {
            release.countDown()
            context.stopService(Intent(context, DownloadService::class.java))
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    @Test
    fun inlineQueueEntersForegroundBeforeReplayGainRecovery() {
        verifyStartup(fromFile = false)
    }

    @Test
    fun fileQueueEntersForegroundBeforeReplayGainRecovery() {
        verifyStartup(fromFile = true)
    }

    private fun verifyStartup(fromFile: Boolean) {
        // This test writes worker snapshots. Run only on a disposable install.
        assumeTrue(
            InstrumentationRegistry.getArguments()
                .getString("download_service_startup") == "true",
        )
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val intent = Intent(context, DownloadService::class.java)
        val payload = File.createTempFile("invalid-download-", ".json", context.cacheDir)
        payload.writeText("invalid queue JSON")
        instrumentation.uiAutomation.adoptShellPermissionIdentity(
            "android.permission.START_FOREGROUND_SERVICES_FROM_BACKGROUND",
        )
        try {
            assertFalse("No existing download may be interrupted", isPresent(activityManager))
            // Simulate a slow journal recovery without relying on large files
            // or a device-specific timing threshold. The service must already
            // be foreground while waiting for this lock, even for bad input.
            synchronized(DownloadService.NATIVE_REPLAYGAIN_JOURNAL_FILE_LOCK) {
                if (fromFile) {
                    DownloadService.startNativeQueueFromFiles(context, payload.path)
                } else {
                    DownloadService.startNativeQueue(context, "invalid queue JSON")
                }
                awaitState("Download service did not enter foreground before recovery") {
                    isForeground(activityManager)
                }
            }
            awaitState("Invalid queue left the foreground service running") {
                !isPresent(activityManager)
            }
            assertFalse(DownloadService.isServiceRunning())
            // A fresh start after the rejected queue must still work.
            DownloadService.start(context, "Startup test")
            awaitState("Service could not restart after rejecting the queue") {
                isForeground(activityManager)
            }
            DownloadService.stop(context)
            awaitState("Stop left the service running") { !isPresent(activityManager) }
        } finally {
            context.stopService(intent)
            payload.delete()
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    @Suppress("DEPRECATION")
    private fun isPresent(manager: ActivityManager): Boolean =
        manager.getRunningServices(Int.MAX_VALUE).any {
            it.service.className == DownloadService::class.java.name
        }

    @Suppress("DEPRECATION")
    private fun isForeground(manager: ActivityManager): Boolean =
        manager.getRunningServices(Int.MAX_VALUE).any {
            it.service.className == DownloadService::class.java.name && it.foreground
        }

    private fun awaitState(message: String, condition: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + 3_000
        while (!condition() && SystemClock.elapsedRealtime() < deadline) {
            SystemClock.sleep(20)
        }
        assertTrue(message, condition())
    }
}
