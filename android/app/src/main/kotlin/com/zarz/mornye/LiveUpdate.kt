package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.RectF
import android.graphics.drawable.Icon
import android.os.Build
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.graphics.drawable.IconCompat
import kotlin.math.min

/** How far a run of downloads is: [done] of [total] songs, [percent] of the whole. */
internal data class RunProgress(val done: Int, val total: Int, val percent: Int) {
    /** The song it is at, counted from one. */
    val at: Int get() = min(done + 1, total)
}

/** Whether a download run moves on by itself; a waiting one is not live. */
internal fun isLiveDownloadStatus(status: String): Boolean =
    status == "preparing" || status == "downloading" || status == "finalizing"

/** User-started work worth following; a scan may start by itself. */
internal fun isLiveWorkKind(kind: String): Boolean =
    kind.startsWith("batch_") || kind.startsWith("link_transfer_") ||
        kind == "app_update" || kind == "podcast_download"

/** The status bar chip: "4/9" for several songs, else "78%". Android shows seven characters. */
internal fun liveChipText(run: RunProgress, count: String = OutsideLook.COUNT_SONGS): String? {
    val songs = "${run.at}/${run.total}"
    return when {
        count == OutsideLook.COUNT_OFF -> null
        count == OutsideLook.COUNT_SONGS && run.total > 1 && songs.length <= 7 -> songs
        run.percent >= 0 -> "${run.percent.coerceAtMost(100)}%"
        else -> null
    }
}

/** The line of a notification that shows something on its way. */
internal class RunBar(
    /** From 0 to 1, or less than 0 while nobody knows. */
    val part: Float,
    val color: Int,
    /** What rides on the line. */
    val tracker: Bitmap,
    /** One colour per song, or none for a line in one piece. */
    val parts: List<Int> = emptyList(),
    val start: Int = 0,
    val end: Int = 0,
    /** Nothing moves at the moment. */
    val still: Boolean = false,
    /** Draws the songs above the line on a width in dp, where there is room for them. */
    val row: ((Canvas, Float, Tones) -> Unit)? = null,
)

private const val ROW_HEIGHT = 84f
private const val LINE_HEIGHT = 32f

// SystemUI on OPPO, OnePlus, and realme (OPLUS) can fail to inflate notification_run
// after an update (#1283). The failure is reported after notify returns and kills the app.
internal fun supportsRunViews(manufacturer: String, brand: String): Boolean =
    !isOplusBrand(manufacturer, brand)

/**
 * Shows [title], [text] and [bar]. Android 16 and later draws the line itself
 * and, if [live], a chip in the status bar. On ColorOS 17 / OxygenOS 17 (API 37+),
 * also attaches Fluid Cloud capsule and card template extras. Android 12 to 15
 * gets the app's own drawing where supported. Other devices use the system progress bar.
 */
internal fun NotificationCompat.Builder.showRun(
    context: Context, title: String, text: String, picture: Bitmap?, bar: RunBar, live: Boolean, chip: String?,
    allowCustomViews: Boolean = supportsRunViews(Build.MANUFACTURER, Build.BRAND),
    subText: String? = null,
    oplusActions: List<OplusCapsuleAction> = emptyList(),
    isOplus: Boolean = isOplusDevice(),
): NotificationCompat.Builder {
    setContentTitle(title).setContentText(text).setLargeIcon(picture)
    if (live) {
        setRequestPromotedOngoing(true)
        chip?.let(::setShortCriticalText)
        if (Build.VERSION.SDK_INT >= OPLUS_CUSTOM_TEMPLATE_MIN_SDK && isOplus && !chip.isNullOrBlank()) {
            val capsuleIcon = Icon.createWithBitmap(scaleCapsuleBitmap(picture ?: bar.tracker))
            val cardLines = listOfNotNull(text.ifBlank { null }, subText?.ifBlank { null })
            attachOplusLiveAlertTemplate(
                icon = capsuleIcon,
                iconExtraKey = "mornye_run_capsule_icon",
                leftText = null,
                rightText = chip,
                title = title,
                lines = cardLines,
                criticalContent = text.ifBlank { subText.orEmpty() },
                actions = oplusActions.take(2),
                actionPiPrefix = "mornye_run_capsule_action_",
                isOplus = isOplus,
            )
        }
    }
    val dark = OutsideArt.isDark(context)
    when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA -> setStyle(progressStyle(context, bar, dark))
        // A bar that knows no end moves by itself only in the system's look.
        Build.VERSION.SDK_INT >= 31 && bar.part >= 0 && allowCustomViews -> {
            val tones = OutsideArt.tones(bar.color, dark)
            setLargeIcon(null as Bitmap?)
            setStyle(NotificationCompat.DecoratedCustomViewStyle())
            setCustomContentView(runViews(context, title, text, picture, bar, tones, big = false))
            setCustomBigContentView(runViews(context, title, text, picture, bar, tones, big = true))
        }
        bar.part < 0 -> setProgress(0, 0, true)
        else -> setProgress(100, (bar.part * 100).toInt(), false)
    }
    return this
}

private fun progressStyle(context: Context, bar: RunBar, dark: Boolean): NotificationCompat.ProgressStyle {
    val parts = bar.parts.ifEmpty { listOf(bar.color) }
    val each = 1000 / parts.size
    val style = NotificationCompat.ProgressStyle()
        .setStyledByProgress(true)
        .setProgressIndeterminate(bar.part < 0)
        .setProgress((bar.part.coerceIn(0f, 1f) * each * parts.size).toInt())
    for (color in parts) {
        style.addProgressSegment(NotificationCompat.ProgressStyle.Segment(each).setColor(OutsideArt.lively(color, dark)))
    }
    if (bar.part >= 0) style.setProgressTrackerIcon(IconCompat.createWithBitmap(bar.tracker))
    val ink = if (dark) 0xffe8e8e8.toInt() else 0xff3a3a3a.toInt()
    fun mark(icon: Int) = IconCompat.createWithBitmap(
        OutsideArt.sheet(context, 24f, 24f) { OutsideArt.icon(context, it, icon, 12f, 12f, 22f, ink) },
    )
    if (bar.start != 0) style.setProgressStartIcon(mark(bar.start))
    if (bar.end != 0) style.setProgressEndIcon(mark(bar.end))
    return style
}

private fun runViews(
    context: Context, title: String, text: String, picture: Bitmap?, bar: RunBar, tones: Tones, big: Boolean,
): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.notification_run)
    views.setTextViewText(R.id.run_title, title)
    views.setTextViewText(R.id.run_text, text)
    views.setImageViewBitmap(R.id.run_picture, picture ?: bar.tracker)
    val row = bar.row
    views.setViewVisibility(R.id.run_line, if (big) View.VISIBLE else View.GONE)
    views.setViewVisibility(R.id.run_picture, if (big && row != null) View.GONE else View.VISIBLE)
    if (!big || Build.VERSION.SDK_INT < 31) return views
    val width = min(520, context.resources.configuration.screenWidthDp - 94).toFloat()
    val height = if (row != null) ROW_HEIGHT else LINE_HEIGHT
    views.setViewLayoutHeight(R.id.run_line, height, TypedValue.COMPLEX_UNIT_DIP)
    views.setImageViewBitmap(R.id.run_line, OutsideArt.sheet(context, width, height) { canvas ->
        val swell = if (bar.still) 0f else 3f
        if (row != null) {
            row(canvas, width, tones)
            OutsideArt.wave(canvas, 1f, width - 1, 73f, bar.part, 5f, swell, 20f, tones.accent, tones.track)
            return@sheet
        }
        val middle = height / 2
        val from = if (bar.start != 0) 30f else 1f
        val to = if (bar.end != 0) width - 30 else width - 1
        if (bar.start != 0) OutsideArt.icon(context, canvas, bar.start, 11f, middle, 22f, tones.soft)
        if (bar.end != 0) OutsideArt.icon(context, canvas, bar.end, width - 11, middle, 22f, tones.soft)
        OutsideArt.wave(canvas, from, to, middle, bar.part, 5f, swell, 20f, tones.accent, tones.track)
        val radius = 13f
        val x = (from + (to - from) * bar.part).coerceIn(from + radius, to - radius)
        canvas.drawBitmap(
            bar.tracker, null, RectF(x - radius, middle - radius, x + radius, middle + radius), OutsideArt.fill(Color.WHITE),
        )
    })
    return views
}
