package com.zarz.mornye

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ImpellerCompatibilityTest {
    @Test
    fun tecnoPlayerFreezeFallbackOnlyAppliesToPova6OnAndroid15() {
        assertTrue(hasReportedPlayerFreeze(35, "TECNO", "TECNO LI7"))
        assertTrue(hasReportedPlayerFreeze(35, "tecno", "tecno li7"))
        assertTrue(hasReportedPlayerFreeze(35, "Tecno", "LI7"))
        assertFalse(hasReportedPlayerFreeze(34, "TECNO", "TECNO LI7"))
        assertFalse(hasReportedPlayerFreeze(36, "TECNO", "TECNO LI7"))
        assertFalse(hasReportedPlayerFreeze(35, "TECNO", "TECNO LI7A"))
        assertFalse(hasReportedPlayerFreeze(35, "Other", "LI7"))
    }

    @Test
    fun xiaomiPlayerFreezeFallbackOnlyAppliesToReportedPocoOnAndroid17() {
        assertTrue(hasReportedPlayerFreeze(37, "Xiaomi", "2511FPC34G"))
        assertTrue(hasReportedPlayerFreeze(37, "XIAOMI", "2511fpc34g"))
        assertFalse(hasReportedPlayerFreeze(36, "Xiaomi", "2511FPC34G"))
        assertFalse(hasReportedPlayerFreeze(38, "Xiaomi", "2511FPC34G"))
        assertFalse(hasReportedPlayerFreeze(37, "Xiaomi", "2511FPC34I"))
        assertFalse(hasReportedPlayerFreeze(37, "Other", "2511FPC34G"))
    }

    @Test
    fun knownRasterCrashUsesFallbackOnTheReportedDeviceAndAndroidVersion() {
        assertTrue(hasKnownImpellerRasterCrash(35, "Xiaomi", "25053PC47I"))
        assertTrue(hasKnownImpellerRasterCrash(35, "XIAOMI", "25053pc47i"))
        assertTrue(hasKnownImpellerRasterCrash(36, "Xiaomi", "23090RA98G"))
        assertFalse(hasKnownImpellerRasterCrash(35, "Xiaomi", "23090RA98G"))
    }

    @Test
    fun samsungVulkanCrashUsesFallbackOnTheReportedDeviceAndAndroidVersion() {
        assertTrue(hasKnownImpellerRasterCrash(36, "samsung", "SM-S711B"))
        assertTrue(hasKnownImpellerRasterCrash(36, "SAMSUNG", "sm-s711b"))
    }

    @Test
    fun sonySnapshotCrashUsesFallbackOnTheReportedDeviceAndAndroidVersion() {
        assertTrue(hasKnownImpellerRasterCrash(33, "Sony", "SOG04"))
        assertTrue(hasKnownImpellerRasterCrash(33, "SONY", "sog04"))
    }

    @Test
    fun sonyFramebufferCrashUsesFallbackOnlyOnSo51cWithAndroid14() {
        assertTrue(hasKnownImpellerRasterCrash(34, "Sony", "SO-51C"))
        assertTrue(hasKnownImpellerRasterCrash(34, "SONY", "so-51c"))
        assertFalse(hasKnownImpellerRasterCrash(33, "Sony", "SO-51C"))
        assertFalse(hasKnownImpellerRasterCrash(35, "Sony", "SO-51C"))
        assertFalse(hasKnownImpellerRasterCrash(34, "Sony", "SO-51D"))
        assertFalse(hasKnownImpellerRasterCrash(34, "Other", "SO-51C"))
    }

    @Test
    fun realmeMaliCrashUsesFallbackOnlyOnRmx5085WithAndroid16() {
        assertTrue(hasKnownImpellerRasterCrash(36, "realme", "RMX5085"))
        assertTrue(hasKnownImpellerRasterCrash(36, "REALME", "rmx5085"))
        assertFalse(hasKnownImpellerRasterCrash(35, "realme", "RMX5085"))
        assertFalse(hasKnownImpellerRasterCrash(37, "realme", "RMX5085"))
        assertFalse(hasKnownImpellerRasterCrash(36, "realme", "RMX5086"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Other", "RMX5085"))
    }

    @Test
    fun oppoMaliCrashUsesFallbackOnlyOnCph2873WithAndroid17() {
        assertTrue(hasKnownImpellerRasterCrash(37, "OPPO", "CPH2873"))
        assertTrue(hasKnownImpellerRasterCrash(37, "Oppo", "cph2873"))
        assertFalse(hasKnownImpellerRasterCrash(36, "OPPO", "CPH2873"))
        assertFalse(hasKnownImpellerRasterCrash(38, "OPPO", "CPH2873"))
        assertFalse(hasKnownImpellerRasterCrash(37, "OPPO", "CPH2874"))
        assertFalse(hasKnownImpellerRasterCrash(37, "Other", "CPH2873"))
    }

    @Test
    fun pixelMaliFenceCrashUsesFallbackOnlyOnTheReportedDeviceAndAndroidVersion() {
        assertTrue(hasKnownImpellerRasterCrash(37, "Google", "Pixel 9a"))
        assertTrue(hasKnownImpellerRasterCrash(37, "GOOGLE", "pixel 9a"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Google", "Pixel 9a"))
        assertFalse(hasKnownImpellerRasterCrash(38, "Google", "Pixel 9a"))
        assertFalse(hasKnownImpellerRasterCrash(37, "Google", "Pixel 9"))
        assertFalse(hasKnownImpellerRasterCrash(37, "Other", "Pixel 9a"))
    }

    @Test
    fun infinixMaliCrashUsesFallbackOnlyOnX6876WithAndroid16() {
        assertTrue(hasKnownImpellerRasterCrash(36, "INFINIX", "Infinix X6876"))
        assertTrue(hasKnownImpellerRasterCrash(36, "infinix", "infinix x6876"))
        assertFalse(hasKnownImpellerRasterCrash(35, "Infinix", "Infinix X6876"))
        assertFalse(hasKnownImpellerRasterCrash(37, "Infinix", "Infinix X6876"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Infinix", "Infinix X6876B"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Other", "Infinix X6876"))
    }

    @Test
    fun surfaceTeardownAnrUsesFallbackOnlyOnTheReportedDeviceAndAndroidVersion() {
        assertTrue(hasReportedImpellerSurfaceAnr(34, "Xiaomi", "22071219CG"))
        assertTrue(hasReportedImpellerSurfaceAnr(34, "XIAOMI", "22071219cg"))
        assertFalse(hasReportedImpellerSurfaceAnr(33, "Xiaomi", "22071219CG"))
        assertFalse(hasReportedImpellerSurfaceAnr(35, "Xiaomi", "22071219CG"))
        assertFalse(hasReportedImpellerSurfaceAnr(34, "Xiaomi", "22071219CI"))
        assertFalse(hasReportedImpellerSurfaceAnr(34, "Other", "22071219CG"))
    }

    @Test
    fun pixelSurfaceAnrFallbackCoversBothFamiliesAcrossAndroidVersions() {
        for (family in listOf("Pixel 10", "Pixel 11")) {
            for (suffix in listOf("", "a", " Pro", " Pro XL", " Pro Fold", " Fold")) {
                val model = family + suffix
                for (sdk in 36..38) {
                    assertTrue(hasReportedImpellerSurfaceAnr(sdk, "Google", model))
                    assertTrue(hasReportedImpellerSurfaceAnr(sdk, "GOOGLE", model.lowercase()))
                    assertFalse(hasReportedImpellerSurfaceAnr(sdk, "Other", model))
                }
            }
        }
        for (model in listOf("Pixel 9 Pro", "Pixel 12", "Pixel 100", "Pixel 110", "My Pixel 10")) {
            assertFalse(hasReportedImpellerSurfaceAnr(37, "Google", model))
        }
    }

    @Test
    fun vivoSurfaceAnrUsesFallbackOnlyOn1920WithAndroid12() {
        assertTrue(hasReportedImpellerSurfaceAnr(31, "vivo", "vivo 1920"))
        assertTrue(hasReportedImpellerSurfaceAnr(31, "VIVO", "Vivo 1920"))
        assertFalse(hasReportedImpellerSurfaceAnr(30, "vivo", "vivo 1920"))
        assertFalse(hasReportedImpellerSurfaceAnr(32, "vivo", "vivo 1920"))
        assertFalse(hasReportedImpellerSurfaceAnr(31, "vivo", "vivo 1921"))
        assertFalse(hasReportedImpellerSurfaceAnr(31, "Other", "vivo 1920"))
    }

    @Test
    fun infinixSurfaceAnrUsesFallbackOnlyOnX676CWithAndroid12() {
        assertTrue(hasReportedImpellerSurfaceAnr(31, "INFINIX", "Infinix X676C"))
        assertTrue(hasReportedImpellerSurfaceAnr(31, "infinix", "infinix x676c"))
        assertFalse(hasReportedImpellerSurfaceAnr(30, "Infinix", "Infinix X676C"))
        assertFalse(hasReportedImpellerSurfaceAnr(32, "Infinix", "Infinix X676C"))
        assertFalse(hasReportedImpellerSurfaceAnr(31, "Infinix", "Infinix X676"))
        assertFalse(hasReportedImpellerSurfaceAnr(31, "Other", "Infinix X676C"))
    }

    @Test
    fun sonyFallbackDoesNotIncludeOtherDevicesOrAndroidVersions() {
        assertFalse(hasKnownImpellerRasterCrash(32, "Sony", "SOG04"))
        assertFalse(hasKnownImpellerRasterCrash(34, "Sony", "SOG04"))
        assertFalse(hasKnownImpellerRasterCrash(33, "Sony", "SOG05"))
        assertFalse(hasKnownImpellerRasterCrash(33, "Other", "SOG04"))
    }

    @Test
    fun samsungFallbackDoesNotIncludeOtherDevicesOrAndroidVersions() {
        assertFalse(hasKnownImpellerRasterCrash(35, "samsung", "SM-S711B"))
        assertFalse(hasKnownImpellerRasterCrash(37, "samsung", "SM-S711B"))
        assertFalse(hasKnownImpellerRasterCrash(36, "samsung", "SM-S711U"))
        assertFalse(hasKnownImpellerRasterCrash(36, "samsung", "SM-S911B"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Other", "SM-S711B"))
    }

    @Test
    fun glesBlitFallbackOnlyAppliesToTheReportedNeonOnAndroid14() {
        val model = "Neon Smarta 2 T"
        assertTrue(hasKnownImpellerRasterCrash(34, "Safaricom", model))
        assertTrue(hasKnownImpellerRasterCrash(34, "SAFARICOM", "neon smarta 2 t"))
        assertFalse(hasKnownImpellerRasterCrash(33, "Safaricom", model))
        assertFalse(hasKnownImpellerRasterCrash(35, "Safaricom", model))
        assertFalse(hasKnownImpellerRasterCrash(34, "Safaricom", "Neon Smarta 2"))
        assertFalse(hasKnownImpellerRasterCrash(34, "Other", model))
    }

    @Test
    fun otherDevicesAndAndroidVersionsKeepTheirExistingRendererPolicy() {
        assertFalse(hasKnownImpellerRasterCrash(34, "Xiaomi", "25053PC47I"))
        assertFalse(hasKnownImpellerRasterCrash(36, "Xiaomi", "25053PC47I"))
        assertFalse(hasKnownImpellerRasterCrash(37, "Xiaomi", "25053PC47I"))
        assertFalse(hasKnownImpellerRasterCrash(35, "Xiaomi", "25053PC47G"))
        assertFalse(hasKnownImpellerRasterCrash(35, "Other", "25053PC47I"))
    }
}
