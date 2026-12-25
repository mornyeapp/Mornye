package com.zarz.mornye

import android.os.BatteryManager
import android.os.PowerManager
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OptionalWorkPowerMonitorTest {
    @Test
    fun olderPhonesNeedHealthyBatteryAndPowerSaverOff() {
        assertTrue(pauseOptionalWork(false, null, null))
        assertTrue(pauseOptionalWork(false, null, BatteryManager.BATTERY_HEALTH_UNKNOWN))
        assertTrue(pauseOptionalWork(false, null, BatteryManager.BATTERY_HEALTH_OVERHEAT))
        assertTrue(pauseOptionalWork(true, null, BatteryManager.BATTERY_HEALTH_GOOD))
        assertFalse(pauseOptionalWork(false, null, BatteryManager.BATTERY_HEALTH_GOOD))
    }

    @Test
    fun firstThermalWarningOrBatteryOverheatStopsWorkIndependently() {
        val cool = PowerManager.THERMAL_STATUS_NONE
        assertFalse(pauseOptionalWork(false, cool, null))
        assertTrue(pauseOptionalWork(true, cool, null))
        assertTrue(pauseOptionalWork(false, cool, BatteryManager.BATTERY_HEALTH_OVERHEAT))
        assertTrue(pauseOptionalWork(false, PowerManager.THERMAL_STATUS_LIGHT, BatteryManager.BATTERY_HEALTH_GOOD))
        assertTrue(pauseOptionalWork(false, PowerManager.THERMAL_STATUS_SEVERE, null))
    }
}
