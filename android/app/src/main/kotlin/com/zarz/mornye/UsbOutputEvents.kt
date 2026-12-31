package com.zarz.mornye

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * `com.zarz.mornye/usb_output`: whether a USB audio output is attached, what
 * it is called and whether this Android can pass songs on to it unchanged. On
 * listen, then again whenever one comes or goes. Main thread only.
 */
internal class UsbOutputEvents(context: Context) : EventChannel.StreamHandler {
    private val appContext = context.applicationContext
    private val audio = appContext.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = emit()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = emit()
    }

    // Direct USB takes the DAC away from Android's audio, which then no longer reports it.
    private val plugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = emit()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        if (sink == null) {
            audio.registerAudioDeviceCallback(devices, main)
            val filter = IntentFilter(UsbManager.ACTION_USB_DEVICE_ATTACHED).apply {
                addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            }
            if (Build.VERSION.SDK_INT >= 33) {
                appContext.registerReceiver(plugged, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION", "UnspecifiedRegisterReceiverFlag")
                appContext.registerReceiver(plugged, filter)
            }
        }
        sink = events
        emit()
    }

    override fun onCancel(arguments: Any?) {
        if (sink == null) return
        sink = null
        audio.unregisterAudioDeviceCallback(devices)
        appContext.unregisterReceiver(plugged)
    }

    private fun emit() {
        // An unreadable answer counts as connected, as it does before a song loads.
        val output = runCatching { attached(appContext) }.getOrDefault(Attached(null))
        sink?.success(
            mapOf(
                "connected" to (output != null),
                "name" to output?.name,
                "directId" to output?.direct?.deviceId,
                "directName" to output?.direct?.let { outputName(it.productName, Build.MODEL) },
                "passesSongs" to (Build.VERSION.SDK_INT >= 34),
            ),
        )
    }

    internal class Attached(val name: String?, val direct: UsbDevice? = null)

    internal companion object {
        fun directDevice(manager: UsbManager, activeId: Int? = null): UsbDevice? =
            manager.deviceList.values.filter { activeId == null || it.deviceId == activeId }
                .filter(::playsAudio).minByOrNull { it.deviceId }

        /** The attached USB audio output, by either view Android offers, or null. */
        fun attached(context: Context): Attached? {
            val known = context.getSystemService(AudioManager::class.java)
                .getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .firstOrNull {
                    it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
                }
            // AudioManager can list a different DAC first, particularly
            // while the direct driver owns one of two identical devices.
            val direct = directDevice(context.getSystemService(UsbManager::class.java))
            if (known == null && direct == null) return null
            return Attached(outputName(known?.productName ?: direct?.productName, Build.MODEL), direct)
        }

        private fun playsAudio(device: UsbDevice) = (0 until device.interfaceCount).any {
            device.getInterface(it).interfaceClass == 1 && device.getInterface(it).interfaceSubclass == 2
        }

        /** Android names an output it knows nothing of after the phone, which says nothing. */
        internal fun outputName(product: CharSequence?, phone: String?): String? {
            // Android prefixes some with the bus: "USB-Audio - Example DAC".
            val name = product?.toString()?.removePrefix("USB-Audio - ")?.trim().orEmpty()
            return name.takeUnless { it.isEmpty() || it.equals(phone, ignoreCase = true) }
        }
    }
}
