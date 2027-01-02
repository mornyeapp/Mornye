package com.zarz.mornye

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal const val EXTRA_OPLUS_LIVE_ALERT_CAPSULE = "oplus.livealert.capsule"
internal const val EXTRA_OPLUS_LIVE_ALERT_CARD = "oplus.livealert.card"
internal const val OPLUS_CUSTOM_TEMPLATE_MIN_SDK = 37
internal const val OPLUS_CAPSULE_ICON_MAX_PX = 96

internal data class OplusCapsuleAction(val label: String, val pendingIntent: PendingIntent)

internal data class CapsuleTextSplit(val left: String, val right: String)

private val WHITESPACE_RUN = Regex("\\s+")
private val CJK_BREAK_STOPS = setOf(
    '、'.code,
    '。'.code,
    '，'.code,
    '！'.code,
    '？'.code,
    '；'.code,
    '：'.code,
)

/** Whether [manufacturer] or [brand] belongs to OPPO / OnePlus / realme (OPLUS SystemUI). */
internal fun isOplusBrand(manufacturer: String, brand: String): Boolean {
    fun matches(value: String): Boolean {
        val normalized = value.trim()
        return normalized.equals("oppo", ignoreCase = true) ||
            normalized.equals("oneplus", ignoreCase = true) ||
            normalized.equals("realme", ignoreCase = true)
    }
    return matches(manufacturer) || matches(brand)
}

/** Reads `ro.build.version.oplusrom` via reflection when running on Android. */
internal fun readOplusRomVersion(): String = runCatching {
    val systemProperties = Class.forName("android.os.SystemProperties")
    val get = systemProperties.getMethod("get", String::class.java)
    get.invoke(null, "ro.build.version.oplusrom")?.toString().orEmpty()
}.getOrDefault("")

/** Whether the current device runs ColorOS / OxygenOS / Realme UI. */
internal fun isOplusDevice(
    manufacturer: String = Build.MANUFACTURER,
    brand: String = Build.BRAND,
    oplusRomVersion: String = readOplusRomVersion(),
): Boolean = isOplusBrand(manufacturer, brand) || oplusRomVersion.isNotBlank()

/** Whether Android 16+ promoted Live Alerts are enabled for Mornye on this device. */
internal fun canPostPromotedLiveCapsule(
    context: Context,
    sdkInt: Int = Build.VERSION.SDK_INT,
): Boolean {
    if (sdkInt < Build.VERSION_CODES.BAKLAVA) return false
    val manager = context.getSystemService(NotificationManager::class.java) ?: return false
    return runCatching {
        manager.areNotificationsEnabled() && manager.canPostPromotedNotifications()
    }.getOrDefault(false)
}

/** Whether to attach ColorOS 17 / OxygenOS 17 `oplus.livealert.*` template JSON extras. */
internal fun shouldAttachOplusCustomTemplate(
    sdkInt: Int,
    isOplus: Boolean,
    hasIcon: Boolean,
    chipText: String?,
): Boolean = sdkInt >= OPLUS_CUSTOM_TEMPLATE_MIN_SDK &&
    isOplus &&
    hasIcon &&
    !chipText.isNullOrBlank()

private fun codePointWidth(codePoint: Int): Int = when (codePoint) {
    in 0x1100..0x115F,
    in 0x2E80..0xA4CF,
    in 0xAC00..0xD7A3,
    in 0xF900..0xFAFF,
    in 0xFE30..0xFE4F,
    in 0xFF00..0xFF60,
    in 0xFFE0..0xFFE6,
    -> 2
    else -> 1
}

/** Display width of [text], counting CJK and full-width codepoints as 2. */
internal fun capsuleTextWidth(text: String): Int {
    var width = 0
    var index = 0
    while (index < text.length) {
        val codePoint = Character.codePointAt(text, index)
        width += codePointWidth(codePoint)
        index += Character.charCount(codePoint)
    }
    return width
}

/** Normalizes whitespace and trims [text] to at most [maxWidth] display units without splitting surrogate pairs. */
internal fun trimCapsuleText(text: String, maxWidth: Int): String {
    val clean = text.replace(WHITESPACE_RUN, " ").trim()
    if (clean.isEmpty() || maxWidth <= 0) return ""
    if (capsuleTextWidth(clean) <= maxWidth) return clean
    val limit = if (maxWidth >= 2) maxWidth - 1 else maxWidth
    val builder = StringBuilder()
    var width = 0
    var index = 0
    while (index < clean.length) {
        val codePoint = Character.codePointAt(clean, index)
        val charWidth = codePointWidth(codePoint)
        if (width + charWidth > limit) break
        builder.appendCodePoint(codePoint)
        width += charWidth
        index += Character.charCount(codePoint)
    }
    val trimmed = builder.toString().trimEnd()
    return if (maxWidth >= 2 && trimmed.isNotEmpty()) "$trimmed…" else trimmed
}

/**
 * Splits [text] across the left (`firstTitle`) and right (`lastTitle`) sides of a symmetric
 * ColorOS 17 / OxygenOS 17 Fluid Cloud capsule. Short text stays on the right side.
 */
internal fun splitCapsuleText(
    text: String,
    leftMaxWidth: Int = 10,
    rightMaxWidth: Int = 12,
): CapsuleTextSplit {
    val clean = text.replace(WHITESPACE_RUN, " ").trim()
    if (clean.isEmpty()) return CapsuleTextSplit("", "")
    if (capsuleTextWidth(clean) <= rightMaxWidth) return CapsuleTextSplit("", clean)
    if (leftMaxWidth <= 0) return CapsuleTextSplit("", trimCapsuleText(clean, rightMaxWidth))

    var index = 0
    var width = 0
    var lastSafeBreak = -1
    var hardBreak = 0
    while (index < clean.length) {
        val codePoint = Character.codePointAt(clean, index)
        val charCount = Character.charCount(codePoint)
        val nextWidth = width + codePointWidth(codePoint)
        if (nextWidth > leftMaxWidth) break
        width = nextWidth
        index += charCount
        hardBreak = index
        if (codePoint == ' '.code || codePoint in CJK_BREAK_STOPS) {
            lastSafeBreak = index
        }
    }
    val splitAt = if (lastSafeBreak > 0) lastSafeBreak else hardBreak
    val left = clean.substring(0, splitAt).trim()
    val right = trimCapsuleText(clean.substring(splitAt).trim(), rightMaxWidth)
    return CapsuleTextSplit(left = left, right = right)
}

private fun oplusText(value: String): JSONObject =
    JSONObject().put("text", value).put("desc", value)

private fun oplusIcon(iconExtraKey: String, shape: String?, size: String?): JSONObject =
    JSONObject().put(
        "Icon",
        JSONObject()
            .put("icon", "icon/$iconExtraKey")
            .apply {
                if (!shape.isNullOrBlank()) put("shape", shape)
                if (!size.isNullOrBlank()) put("size", size)
            },
    )

/**
 * Builds the `oplus.livealert.capsule` JSON payload for a symmetric pill around the camera cutout.
 * Always pair with [buildOplusCardJson]; ColorOS rejects capsule-only templates.
 */
internal fun buildOplusCapsuleJson(
    leftText: String?,
    rightText: String?,
    iconExtraKey: String,
): String {
    val data = JSONObject()
        .put("type", "t_sym")
        .put("firstIcon", oplusIcon(iconExtraKey, shape = "CIRCLE", size = "SMALL"))
    if (!leftText.isNullOrBlank()) {
        data.put("firstTitle", oplusText(leftText))
    }
    if (!rightText.isNullOrBlank()) {
        data.put("lastTitle", oplusText(rightText).put("position", 4))
    }
    return JSONObject().put("capsuleData", data).toString()
}

/** Builds the `oplus.livealert.card` JSON payload for the expanded Fluid Cloud card. */
internal fun buildOplusCardJson(
    title: String,
    lines: List<String>,
    criticalContent: String,
    iconExtraKey: String,
    actionLabels: List<String> = emptyList(),
    actionPiPrefix: String = "",
): String {
    val labels = JSONArray()
    for (line in lines) {
        if (line.isNotBlank()) {
            labels.put(JSONArray().put(oplusText(line)))
        }
    }
    val card = JSONObject()
        .put(
            "primaryData",
            JSONObject()
                .put("type", "t_standard")
                .put("icon", oplusIcon(iconExtraKey, shape = "SQUARE", size = null))
                .put("title", oplusText(title))
                .put("labels", labels),
        )
        .put(
            "criticalData",
            JSONObject()
                .put("type", "t_sym_action")
                .put("firstIcon", oplusIcon(iconExtraKey, shape = null, size = "SMALL"))
                .put("firstTitle", oplusText(title))
                .put("firstContent", oplusText(criticalContent)),
        )
    if (actionLabels.isNotEmpty()) {
        val btns = JSONArray()
        actionLabels.forEachIndexed { index, label ->
            btns.put(
                JSONObject()
                    .put("type", "TEXT_LABEL")
                    .put("style", "BUTTON")
                    .put("text", label)
                    .put("desc", label)
                    .put("intent", "pi/$actionPiPrefix$index"),
            )
        }
        card.put(
            "extensionData",
            JSONObject()
                .put("type", "t_actions")
                .put("arr", "eqd")
                .put("btns", btns),
        )
    }
    return card.toString()
}

/** Creates a bounded copy of [source] safe for `Notification.extras` and decoupled from caller recycling. */
internal fun scaleCapsuleBitmap(source: Bitmap, maxSidePx: Int = OPLUS_CAPSULE_ICON_MAX_PX): Bitmap {
    val width = source.width.coerceAtLeast(1)
    val height = source.height.coerceAtLeast(1)
    val largest = max(width, height)
    val scale = min(1f, maxSidePx.toFloat() / largest.toFloat())
    val targetWidth = (width * scale).roundToInt().coerceAtLeast(1)
    val targetHeight = (height * scale).roundToInt().coerceAtLeast(1)
    val out = Bitmap.createBitmap(targetWidth, targetHeight, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(out)
    canvas.drawBitmap(source, null, Rect(0, 0, targetWidth, targetHeight), null)
    return out
}

/** Attaches ColorOS 17 / OxygenOS 17 Fluid Cloud capsule and card template extras when eligible. */
internal fun NotificationCompat.Builder.attachOplusLiveAlertTemplate(
    icon: Icon?,
    iconExtraKey: String,
    leftText: String?,
    rightText: String?,
    title: String,
    lines: List<String>,
    criticalContent: String,
    actions: List<OplusCapsuleAction> = emptyList(),
    actionPiPrefix: String,
    sdkInt: Int = Build.VERSION.SDK_INT,
    isOplus: Boolean = isOplusDevice(),
): NotificationCompat.Builder {
    val chipText = rightText?.takeIf(String::isNotBlank) ?: leftText
    if (!shouldAttachOplusCustomTemplate(sdkInt, isOplus, icon != null, chipText)) {
        return this
    }
    val extras = Bundle().apply {
        putString(
            EXTRA_OPLUS_LIVE_ALERT_CAPSULE,
            buildOplusCapsuleJson(
                leftText = leftText,
                rightText = rightText,
                iconExtraKey = iconExtraKey,
            ),
        )
        putString(
            EXTRA_OPLUS_LIVE_ALERT_CARD,
            buildOplusCardJson(
                title = title,
                lines = lines,
                criticalContent = criticalContent,
                iconExtraKey = iconExtraKey,
                actionLabels = actions.map(OplusCapsuleAction::label),
                actionPiPrefix = actionPiPrefix,
            ),
        )
        putParcelable(iconExtraKey, icon)
        actions.forEachIndexed { index, action ->
            putParcelable("$actionPiPrefix$index", action.pendingIntent)
        }
    }
    return addExtras(extras)
}
