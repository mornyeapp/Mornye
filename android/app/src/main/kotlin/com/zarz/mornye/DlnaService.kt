package com.zarz.mornye

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.net.Inet4Address

class DlnaService : Service() {
    companion object {
        private const val CHANNEL = "dlna_server"
        private const val ID = 0x4D4C0002
        private const val STOP = "com.zarz.mornye.STOP_DLNA"
        internal var owner: DlnaHostPlugin? = null
        internal var running: DlnaService? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private val manager by lazy { getSystemService(ConnectivityManager::class.java) }
    private var network: Network? = null
    private var multicast: WifiManager.MulticastLock? = null
    private val workLock by lazy { ForegroundWorkLock(this, "Mornye:DLNA", "DlnaService") }
    private val renew = object : Runnable {
        override fun run() {
            workLock.ensure()
            main.postDelayed(this, ForegroundWorkLock.RENEW_INTERVAL_MS)
        }
    }

    private val watch = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) {
            main.post { if (network == this@DlnaService.network) stopSelf() }
        }

        override fun onAvailable(network: Network) {
            main.post { if (network != this@DlnaService.network) stopSelf() }
        }

        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
            main.post {
                if (network == this@DlnaService.network && properties.linkAddresses.none { it == address }) {
                    stopSelf()
                }
            }
        }
    }
    private var address: android.net.LinkAddress? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(CHANNEL, "DLNA", NotificationManager.IMPORTANCE_LOW),
                )
            }
            val stop = PendingIntent.getService(
                this, ID, Intent(this, DlnaService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE,
            )
            val notification = OutsideNotices.builder(this, CHANNEL)
                .setContentTitle("DLNA")
                .setContentText(intent?.getStringExtra("message"))
                .setLargeIcon(NoticePictures.mark(this, R.drawable.ic_notification_airplay, OutsideLook.read(this).shape))
                .setShowWhen(false)
                .setContentIntent(mainActivityContentIntent())
                .setOngoing(true)
                .addAction(0, intent?.getStringExtra("stop"), stop)
                .build()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(ID, notification)
            }
            running = this
            val wifi = manager.activeNetwork
            val capabilities = wifi?.let { manager.getNetworkCapabilities(it) }
            val host = wifi?.let { manager.getLinkProperties(it) }?.linkAddresses?.firstOrNull {
                it.address is Inet4Address && !it.address.isLoopbackAddress && it.prefixLength in 1..32
            }
            if (owner == null || host == null || capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) != true ||
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                owner?.failed("wifi")
                stopSelf()
                return START_NOT_STICKY
            }
            network = wifi
            address = host
            manager.registerDefaultNetworkCallback(watch)
            val wifiManager = applicationContext.getSystemService(WifiManager::class.java)
            multicast = wifiManager.createMulticastLock("Mornye:DLNA")
            multicast?.acquire()
            renew.run()
            owner?.ready(host.address.hostAddress!!, host.prefixLength)
        } catch (error: Exception) {
            android.util.Log.w("DlnaService", "Sharing could not start", error)
            owner?.failed("startup")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        if (network != null) runCatching { manager.unregisterNetworkCallback(watch) }
        network = null
        if (multicast?.isHeld == true) multicast?.release()
        workLock.release()
        running = null
        val plugin = owner
        owner = null
        plugin?.stopped()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
