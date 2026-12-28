package com.zarz.mornye

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioService

/** One connected-device notification for two independent roles, all on the main thread. */
class LinkConnectionService : Service() {
    internal class Host(
        val label: String,
        val ready: () -> Unit,
        val ended: () -> Unit,
    ) {
        var awake = false
    }

    companion object {
        private const val CHANNEL_ID = "link_connection"
        private const val NOTIFICATION_ID = 0x4D4C0001
        private const val TAG = "LinkConnectionService"

        private var clientName: String? = null
        private var host: Host? = null
        private var instance: LinkConnectionService? = null

        private val requested: Boolean get() = clientName != null || host != null

        /** Whether Link can lose the app's task; not while its service still starts. */
        internal val outlivesTask: Boolean
            get() = !requested || instance?.inForeground == true

        /** Keeps the Flutter engine Link runs in while the app has no task. */
        internal fun holdEngine() {
            instance?.bindPlayer()
        }

        private val description: String?
            get() {
                val label = host?.label ?: return clientName
                return clientName?.let { "$label · $it" } ?: label
            }

        /** A start was asked for and has not reached onStartCommand yet. */
        private var starting = false

        fun start(context: Context, name: String): Boolean {
            clientName = name
            if (ensureRunning(context)) return true
            clientName = null
            return false
        }

        fun stop(context: Context) {
            if (clientName == null) return
            clientName = null
            updateOrStop(context)
        }

        internal fun startHosting(context: Context, owner: Host) {
            host = owner
            if (!ensureRunning(context)) {
                host = null
                owner.ended()
            } else if (!starting) {
                owner.ready()
            }
        }

        internal fun stopHosting(context: Context, owner: Host) {
            if (host !== owner) return
            host = null
            updateOrStop(context)
        }

        internal fun setHostAwake(owner: Host, awake: Boolean) {
            if (host !== owner || owner.awake == awake) return
            owner.awake = awake
            instance?.updateWorkLock()
        }

        private fun ensureRunning(context: Context): Boolean {
            if (starting) return true
            val active = instance
            if (active != null && active.inForeground && !active.stopRequested) {
                active.refresh()
                return true
            }
            return try {
                val intent = Intent(context, LinkConnectionService::class.java)
                starting = true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (error: Exception) {
                starting = false
                android.util.Log.w(TAG, "Could not start Link connection service", error)
                false
            }
        }

        private fun updateOrStop(context: Context) {
            if (requested) {
                instance?.refresh()
                return
            }
            instance?.stopRequested = true
            instance?.updateWorkLock()
            // Android ends the app when a service stops before it reached the
            // foreground; onStartCommand promotes it, then stops it itself.
            if (starting) return
            context.stopService(Intent(context, LinkConnectionService::class.java))
        }
    }

    private var inForeground = false
    private var stopRequested = false
    private var shownName: String? = null
    private val mainThread = Handler(Looper.getMainLooper())
    private val workLock = ForegroundWorkLock(this, "Mornye:LinkHost", TAG)
    private val renew = Runnable { updateWorkLock() }

    // The player's service owns the shared engine and destroys it when it ends.
    private var playerBound = false
    private val player = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {}

        override fun onServiceDisconnected(name: ComponentName?) {}
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun bindPlayer() {
        if (playerBound || !inForeground || stopRequested) return
        playerBound = bindService(Intent(this, AudioService::class.java), player, BIND_AUTO_CREATE)
    }

    /** Link ends when the person clears the app from Recents, not when a new icon does. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        val base = rootIntent?.component?.className
        if (AppIcons.removedWithEntry(base, AppIconSwitcher(this).enabledAliases())) return
        stopRequested = true
        // A start still on its way stops itself once it is in the foreground.
        if (starting) dropRequests() else stopSelf()
    }

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Mornye Link", NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) },
            )
        }
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Promote even if a queued start was cancelled before delivery.
        val name = description
        stopRequested = name == null
        try {
            if (!inForeground) {
                val notification = notification(name ?: "Mornye")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                inForeground = true
                shownName = name
            } else {
                refresh()
            }
        } catch (error: Exception) {
            android.util.Log.w(TAG, "Could not promote Link connection service", error)
            starting = false
            stopRequested = true
            dropRequests()
            stopSelf(startId)
            return START_NOT_STICKY
        }
        starting = false
        if (name == null) stopSelf(startId) else host?.ready?.invoke()
        // A killed process must not restart a socket whose Dart owner is gone.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        mainThread.removeCallbacks(renew)
        workLock.release()
        if (instance === this) {
            instance = null
            // A new start can already be queued behind an earlier stop.
            if (!starting) dropRequests()
        }
        if (inForeground) stopForeground(STOP_FOREGROUND_REMOVE)
        inForeground = false
        if (playerBound) unbindService(player)
        playerBound = false
        super.onDestroy()
    }

    private fun dropRequests() {
        clientName = null
        val owner = host
        host = null
        owner?.ended?.invoke()
    }

    private fun updateWorkLock() {
        mainThread.removeCallbacks(renew)
        if (!inForeground || stopRequested || host?.awake != true) {
            workLock.release()
            return
        }
        try {
            workLock.ensure()
            mainThread.postDelayed(renew, ForegroundWorkLock.RENEW_INTERVAL_MS)
        } catch (error: RuntimeException) {
            android.util.Log.w(TAG, "Could not keep the Link host awake", error)
        }
    }

    private fun refresh() {
        if (!inForeground || stopRequested) return
        updateWorkLock()
        val name = description ?: return
        if (shownName == name) return
        try {
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, notification(name))
            shownName = name
        } catch (error: Exception) {
            android.util.Log.w(TAG, "Could not update Link connection notification", error)
        }
    }

    private fun notification(name: String): Notification =
        OutsideNotices.builder(this, CHANNEL_ID)
            .setContentTitle("Mornye Link")
            .setContentText(name)
            .setLargeIcon(NoticePictures.mark(this, R.drawable.ic_notification_laptop, OutsideLook.read(this).shape))
            .setShowWhen(false)
            .setContentIntent(mainActivityContentIntent())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
}
