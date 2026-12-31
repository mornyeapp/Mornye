package xyz.luan.audioplayers.player

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import androidx.annotation.RequiresApi

/** Leave the left/right split of paired hearing aids to Android's music route. */
object MusicOutputRoute {
    @RequiresApi(23)
    fun active(manager: AudioManager): List<AudioDeviceInfo> = runCatching {
        if (Build.VERSION.SDK_INT >= 33) {
            val music = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            manager.getAudioDevicesForAttributes(music)
        } else {
            // With several connected devices these releases cannot tell which is playing.
            listOfNotNull(manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).singleOrNull())
        }
    }.getOrDefault(emptyList())

    fun keepStereo(manager: AudioManager): Boolean? {
        if (Build.VERSION.SDK_INT < 32) return false
        return runCatching { keepStereo(active(manager)) }.getOrNull()
    }

    /** Null while switching routes. Keep the previous decision until the route settles. */
    @RequiresApi(32)
    fun keepStereo(devices: List<AudioDeviceInfo>): Boolean? {
        if (devices.isEmpty()) return null
        return devices.any { device ->
            val legacyLe = device.type == AudioDeviceInfo.TYPE_BLE_HEADSET && Build.VERSION.SDK_INT < 37
            needsStereo(
                device.type,
                legacyLe && (devices.count { it.type == device.type } > 1 ||
                    device.channelCounts.maxOrNull() == 1),
            )
        }
    }

    // Before API 37, LE hearing aids can report separate mono headset endpoints.
    // Do not opt an ordinary stereo headset out of its spatial audio setting.
    fun needsStereo(type: Int, splitLe: Boolean): Boolean =
        type == AudioDeviceInfo.TYPE_HEARING_AID || type == AudioDeviceInfo.TYPE_BLE_HEARING_AID ||
            (type == AudioDeviceInfo.TYPE_BLE_HEADSET && splitLe)
}
