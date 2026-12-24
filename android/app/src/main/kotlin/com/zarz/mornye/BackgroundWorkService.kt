package com.zarz.mornye

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicInteger

/**
 * Keeps user-started work (library batches, scans and app updates)
 * running with the screen off. Without a foreground service the
 * process becomes cached when the activity stops, and Android freezes it.
 *
 * Work is reference-counted by kind; the service stops itself when the last
 * kind ends. Its notification shows the most recently updated work, using the
 * localized title and text supplied by Dart.
 * Progress updates are coalesced on a dedicated notification thread.
 */
class BackgroundWorkService : Service() {
    private data class Work(
        val title: String,
        val text: String,
        val progress: Int,
        val batch: Boolean,
        val live: Boolean,
        /** Set when the app can stop this work. */
        val cancelKind: String? = null,
        val icon: Int = R.drawable.ic_notification_mornye,
    )

    companion object {
        private const val CHANNEL_ID = "background_work"
        private const val WAKELOCK_TAG = "Mornye:BackgroundWorkWakeLock"
        // A late notification write from an old instance cannot replace a new
        // instance's notification, and cleanup cancels only its own id.
        private val notificationIds = AtomicInteger(0x4D570000)

        private val works = LinkedHashMap<String, Work>()
        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        private var instance: BackgroundWorkService? = null

        /**
         * Returns false when Android refuses a foreground service (for example
         * when started from the background); the work then runs as before.
         */
        fun start(
            context: Context,
            kind: String,
            title: String,
            text: String,
            cancellable: Boolean = false,
        ): Boolean {
            synchronized(works) {
                if (instance?.stopping == true) return false
                works.remove(kind)
                works[kind] = work(kind, title, text, -1, cancellable)
            }
            val active = instance
            if (active != null && active.inForeground && !active.stopping) {
                active.notificationRefresh.request()
                return true
            }
            return try {
                val intent = Intent(context, BackgroundWorkService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (e: Exception) {
                synchronized(works) { works.remove(kind) }
                android.util.Log.w("BackgroundWorkService", "Cannot start $kind: ${e.message}")
                false
            }
        }

        /** [progress] is a percentage, or negative for indeterminate. */
        fun update(kind: String, title: String, text: String, progress: Int): Boolean {
            synchronized(works) {
                val current = works[kind] ?: return false
                val work = work(kind, title, text, progress.coerceAtMost(100), current.cancelKind != null)
                if (works[kind] == work && works.keys.lastOrNull() == kind) return true
                works.remove(kind)
                works[kind] = work
            }
            instance?.notificationRefresh?.request()
            return true
        }

        fun stop(kind: String) {
            val idle = synchronized(works) {
                if (works.remove(kind) == null) return
                works.isEmpty()
            }
            val active = instance ?: return
            if (idle) {
                mainHandler.post { active.stopIfIdle() }
            } else {
                active.notificationRefresh.request(immediately = true)
            }
        }

        private fun work(kind: String, title: String, text: String, progress: Int, cancellable: Boolean) = Work(
            title,
            text,
            progress,
            batch = kind.startsWith("batch_"),
            live = isLiveWorkKind(kind),
            cancelKind = kind.takeIf { cancellable },
            icon = when {
                kind.startsWith("link_transfer_in_") -> R.drawable.ic_notification_receive
                kind.startsWith("link_transfer_") -> R.drawable.ic_notification_send
                else -> R.drawable.ic_notification_mornye
            },
        )

        fun isActive(kind: String): Boolean = synchronized(works) { works.containsKey(kind) }
    }

    private val wakeLock = ForegroundWorkLock(this, WAKELOCK_TAG, "BackgroundWorkService")
    private val notificationId = notificationIds.incrementAndGet()
    private lateinit var notificationThread: HandlerThread
    private lateinit var notificationHandler: Handler
    private lateinit var notificationRefresh: CoalescingWorkRefresh
    @Volatile private var inForeground = false
    @Volatile private var stopping = false
    private val renewWakeLock = object : Runnable {
        override fun run() {
            if (!inForeground || stopping) return
            wakeLock.reacquire()
            mainHandler.postDelayed(this, ForegroundWorkLock.RENEW_INTERVAL_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        notificationThread = HandlerThread("Mornye-work-notifications").apply { start() }
        notificationHandler = Handler(notificationThread.looper)
        notificationRefresh = CoalescingWorkRefresh(
            schedule = { task, delay ->
                notificationHandler.postDelayed(task, delay)
            },
            cancel = { task -> notificationHandler.removeCallbacks(task) },
            refresh = { refresh() },
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Background tasks",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Library actions, scans and app updates in progress"
                    setShowBadge(false)
                },
            )
        }
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (stopping) return START_NOT_STICKY
        // startForegroundService requires startForeground even when the work
        // already ended before this command arrived.
        val current = latestWork() ?: Work("Mornye", "", -1, batch = false, live = false)
        if (!inForeground) {
            val notification = buildNotification(current)
            try {
                startDataSyncForeground(notificationId, notification)
            } catch (error: RuntimeException) {
                // Android can accept the start intent, then deny promotion
                // because the background dataSync quota has been exhausted.
                if (!ForegroundServiceStartPolicy.isStartNotAllowed(error)) throw error
                stopForSystemLimit()
                android.util.Log.w("BackgroundWorkService", "Foreground work denied", error)
                return START_NOT_STICKY
            }
            inForeground = true
            acquireWakeLock()
        } else {
            notificationRefresh.request()
        }
        // The initial foreground notification already contains the latest
        // work. Do not immediately repeat it through NotificationManager.
        stopIfIdle()
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopForSystemLimit()
    }

    private fun stopForSystemLimit() {
        stopping = true
        // Acknowledge Android before wake-lock or notification Binder calls.
        // onDestroy releases both, even if a progress write is still in flight.
        stopSelf()
        synchronized(works) { works.clear() }
    }

    override fun onDestroy() {
        stopping = true
        notificationRefresh.close()
        stopWork()
        if (instance === this) instance = null
        // Run cleanup after any in-flight Binder notification write. Never
        // join this thread from a service callback on the main thread.
        notificationHandler.post {
            try {
                getSystemService(NotificationManager::class.java).cancel(notificationId)
            } catch (error: Exception) {
                android.util.Log.w("BackgroundWorkService", "Notification cleanup failed", error)
            } finally {
                notificationThread.quitSafely()
            }
        }
        super.onDestroy()
    }

    private fun latestWork(): Work? = synchronized(works) { works.values.lastOrNull() }

    private fun stopIfIdle() {
        if (instance !== this || !inForeground || stopping || latestWork() != null) return
        stopSelf()
        stopWork()
    }

    private fun refresh() {
        if (!inForeground || stopping) return
        val work = latestWork() ?: return
        try {
            getSystemService(NotificationManager::class.java)
                .notify(notificationId, buildNotification(work))
        } catch (error: Exception) {
            android.util.Log.w("BackgroundWorkService", "Progress notification failed", error)
        }
    }

    private fun stopWork() {
        mainHandler.removeCallbacks(renewWakeLock)
        wakeLock.release()
        if (inForeground) {
            inForeground = false
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
    }

    private fun acquireWakeLock() {
        if (!wakeLock.acquireIfNotHeld()) return
        mainHandler.postDelayed(renewWakeLock, ForegroundWorkLock.RENEW_INTERVAL_MS)
    }

    private fun buildNotification(work: Work): Notification {
        val pendingIntent = mainActivityContentIntent()
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(work.title)
            .setSmallIcon(work.icon)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
        if (work.batch) {
            builder.setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (work.text.isNotEmpty()) {
            builder.setContentText(work.text.lineSequence().first())
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(work.text))
        }
        if (work.progress >= 0) {
            builder.setProgress(100, work.progress, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        if (work.live) builder.asLiveUpdate(RunProgress(0, 1, work.progress))
        work.cancelKind?.let { kind ->
            builder.addAction(
                0,
                getString(R.string.download_notification_cancel),
                workControlIntent(WorkControlReceiver.ACTION_CANCEL_WORK, kind),
            )
        }
        return builder.build()
    }
}
