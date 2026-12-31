package com.zarz.mornye

import android.media.AudioDeviceInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import xyz.luan.audioplayers.player.MusicOutputRoute

class MusicOutputRouteTest {
    @Test
    fun onlyAssistiveAndSplitLeRoutesNeedAnUnspatializedStream() {
        assertTrue(MusicOutputRoute.needsStereo(AudioDeviceInfo.TYPE_HEARING_AID, false))
        assertTrue(MusicOutputRoute.needsStereo(AudioDeviceInfo.TYPE_BLE_HEARING_AID, false))
        assertTrue(MusicOutputRoute.needsStereo(AudioDeviceInfo.TYPE_BLE_HEADSET, true))
        assertFalse(MusicOutputRoute.needsStereo(AudioDeviceInfo.TYPE_BLE_HEADSET, false))
        for (type in listOf(
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLE_SPEAKER, AudioDeviceInfo.TYPE_BLE_BROADCAST,
        )) {
            assertFalse(MusicOutputRoute.needsStereo(type, true))
        }
    }

    @Test
    fun aHandoverKeepsStereoUntilTheNextRouteIsKnownWithoutRepeatedSeeks() {
        val output = Media3SpatialAudio()
        assertFalse(output.update(true, null))
        assertTrue(output.update(true, true))
        assertFalse(output.enabled)
        assertFalse(output.update(true, null))
        assertFalse(output.update(true, true))
        assertFalse(output.enabled)
        assertTrue(output.update(true, false))
        assertTrue(output.enabled)
        assertFalse(output.update(true, false))
        assertTrue(output.update(false, false))
        assertFalse(output.update(false, true))
        assertFalse(output.update(false, false))
        assertFalse(output.enabled)
    }

    @Test
    fun sliderFiltersRedundantStepsButHonorsButtonsAndNewRoutes() {
        // Drag through a full slider in 1000 increments on a 15-step output.
        var step = 0
        val writes = mutableListOf<Int>()
        for (i in 0..1000) {
            step = changedMusicStep(i / 1000.0, step, 15) ?: continue
            writes.add(step)
        }
        assertEquals((1..15).toList(), writes)
        assertNull(changedMusicStep(1.0, 15, 15))
        assertEquals(15, changedMusicStep(1.0, 7, 15))
        assertEquals(75, changedMusicStep(0.5, 15, 150))
        assertEquals(0, changedMusicStep(-1.0, 4, 15))
        assertEquals(15, changedMusicStep(2.0, 4, 15))
        assertNull(changedMusicStep(Double.NaN, 4, 15))
        assertNull(changedMusicStep(0.5, 4, 0))
    }
}
