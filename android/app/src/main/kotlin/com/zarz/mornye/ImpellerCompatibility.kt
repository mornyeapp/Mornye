package com.zarz.mornye

import android.os.Build
import java.util.Locale

// Device detection that decides whether Flutter starts with Impeller disabled. It runs before any
// GL context exists, so the GPU cannot be asked for its name: match the maker, model or chipset.
// MainActivity.ImpellerAwareFlutterFragment stays nested in MainActivity
// because proguard-rules.pro keeps it by that name.

private val PROBLEMATIC_CHIPSETS = listOf(
    "mt6762",
    "mt6765",
    "mt8768",
    "mp0873",
    "msm8974",
    "msm8226",
    "msm8926",
    "apq8084",
)

// Sony Walkman / audio players report MANUFACTURER "SonyAudio" (distinct
// from Xperia phones, which use "Sony"). They ship legacy Vivante GPUs
// whose drivers crash in glLinkProgram with Impeller shaders, and the GL
// renderer string is unavailable when shell args are built, so match on
// the manufacturer instead.
private val PROBLEMATIC_MANUFACTURERS = listOf(
    "sonyaudio",
)

private val PROBLEMATIC_MODELS = listOf(
    "sm-t220",
    "sm-t225",
    "hammerhead",
)

// #1122, #1237, #1279: select Skia for both Pixel families before Flutter
// creates its first surface. Match the generation as a whole (including "a").
private val PIXEL_SKIA_MODELS = Regex("""Pixel (?:10|11)a?(?: .+)?""", RegexOption.IGNORE_CASE)

internal fun hasKnownImpellerRasterCrash(sdk: Int, manufacturer: String, model: String): Boolean =
    (sdk == 35 && manufacturer.equals("xiaomi", ignoreCase = true) &&
        model.equals("25053PC47I", ignoreCase = true)) ||
        (sdk == 36 && manufacturer.equals("xiaomi", ignoreCase = true) &&
            model.equals("23090RA98G", ignoreCase = true)) ||
        (sdk == 36 && manufacturer.equals("samsung", ignoreCase = true) &&
            model.equals("SM-S711B", ignoreCase = true)) ||
        (sdk == 33 && manufacturer.equals("sony", ignoreCase = true) &&
            model.equals("SOG04", ignoreCase = true)) ||
        // #1272: Adreno crashed in vkDestroyFramebuffer on the lock player.
        (sdk == 34 && manufacturer.equals("sony", ignoreCase = true) &&
            model.equals("SO-51C", ignoreCase = true)) ||
        // #1273: the Mali driver crashed as the app went into the background.
        (sdk == 36 && manufacturer.equals("realme", ignoreCase = true) &&
            model.equals("RMX5085", ignoreCase = true)) ||
        // Mali SIGBUS during Impeller image readback and Vulkan presentation.
        (sdk == 37 && manufacturer.equals("oppo", ignoreCase = true) &&
            model.equals("CPH2873", ignoreCase = true)) ||
        // Mornye #1210: the GLES blit pass aborted on the engine's IO thread.
        (sdk == 34 && manufacturer.equals("safaricom", ignoreCase = true) &&
            model.equals("Neon Smarta 2 T", ignoreCase = true)) ||
        // Mornye #1131: Mali crashed during a Vulkan image readback.
        (sdk == 36 && manufacturer.equals("infinix", ignoreCase = true) &&
            model.equals("Infinix X6876", ignoreCase = true)) ||
        // Mornye #1106: Mali aborted while signaling a destroyed fence.
        (sdk == 37 && manufacturer.equals("google", ignoreCase = true) &&
            model.equals("Pixel 9a", ignoreCase = true))

// Mornye 5.5.1 reported ANRs in FlutterJNI.nativeSurfaceDestroyed when
// Android hid the window on these devices.
internal fun hasReportedImpellerSurfaceAnr(sdk: Int, manufacturer: String, model: String): Boolean =
    (sdk == 34 && manufacturer.equals("xiaomi", ignoreCase = true) &&
        model.equals("22071219CG", ignoreCase = true)) ||
        // Mornye #1228: surface teardown blocked the main thread for 16 seconds.
        (sdk == 31 && manufacturer.equals("vivo", ignoreCase = true) &&
            model.equals("vivo 1920", ignoreCase = true)) ||
        // Mornye #1131: surface teardown waited for a Mali GLES snapshot.
        (sdk == 31 && manufacturer.equals("infinix", ignoreCase = true) &&
            model.equals("Infinix X676C", ignoreCase = true)) ||
        (manufacturer.equals("google", ignoreCase = true) && PIXEL_SKIA_MODELS.matches(model))

internal fun hasReportedPlayerFreeze(sdk: Int, manufacturer: String, model: String): Boolean =
    // #1124 and #1235: the Pova 6 stopped drawing mid-fade while audio continued.
    (sdk == 35 && manufacturer.equals("tecno", ignoreCase = true) &&
        (model.equals("TECNO LI7", ignoreCase = true) || model.equals("LI7", ignoreCase = true))) ||
        // #1246: the POCO X8 Pro stopped responding when leaving the player.
        (sdk == 37 && manufacturer.equals("xiaomi", ignoreCase = true) &&
            model.equals("2511FPC34G", ignoreCase = true))

internal fun flutterRendererShellArgs(): Array<String> =
    if (shouldDisableImpeller()) arrayOf("--enable-impeller=false") else emptyArray()

internal fun shouldDisableImpeller(): Boolean {
    val hardware = Build.HARDWARE.lowercase(Locale.ROOT)
    val board = Build.BOARD.lowercase(Locale.ROOT)
    val model = Build.MODEL.lowercase(Locale.ROOT)
    val device = Build.DEVICE.lowercase(Locale.ROOT)
    val manufacturer = Build.MANUFACTURER.lowercase(Locale.ROOT)

    // Apply the scoped renderer workarounds before the legacy hardware checks.
    if (hasKnownImpellerRasterCrash(Build.VERSION.SDK_INT, manufacturer, model) ||
        hasReportedImpellerSurfaceAnr(Build.VERSION.SDK_INT, manufacturer, model) ||
        hasReportedPlayerFreeze(Build.VERSION.SDK_INT, manufacturer, model)
    ) {
        android.util.Log.i("Mornye", "Using Skia for a reported renderer issue on $model")
        return true
    }

    for (problematicManufacturer in PROBLEMATIC_MANUFACTURERS) {
        if (manufacturer.contains(problematicManufacturer)) {
            android.util.Log.i("Mornye", "Matched problematic manufacturer: $problematicManufacturer")
            return true
        }
    }

    for (problematicModel in PROBLEMATIC_MODELS) {
        if (model.contains(problematicModel) || device.contains(problematicModel)) {
            android.util.Log.i("Mornye", "Matched problematic model: $problematicModel")
            return true
        }
    }

    for (chipset in PROBLEMATIC_CHIPSETS) {
        if (hardware.contains(chipset) || board.contains(chipset)) {
            android.util.Log.i("Mornye", "Matched problematic chipset: $chipset")
            return true
        }
    }

    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
        android.util.Log.i("Mornye", "Android < 8.0, using Skia for safety")
        return true
    }

    return false
}
