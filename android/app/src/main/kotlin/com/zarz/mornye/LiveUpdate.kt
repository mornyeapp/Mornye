package com.zarz.mornye

import android.os.Build
import androidx.core.app.NotificationCompat

/** How far a run of downloads is: [done] of [total] songs, [percent] of the whole. */
internal data class RunProgress(val done: Int, val total: Int, val percent: Int)

/** Whether a download run moves on by itself; a waiting one is not live. */
internal fun isLiveDownloadStatus(status: String): Boolean =
    status == "preparing" || status == "downloading" || status == "finalizing"

/** User-started work worth following; a scan may start by itself. */
internal fun isLiveWorkKind(kind: String): Boolean =
    kind.startsWith("batch_") || kind.startsWith("link_transfer_") ||
        kind == "app_update" || kind == "podcast_download"

/** The status bar chip: "12/25" for several songs, else "78%". Android shows seven characters. */
internal fun liveChipText(run: RunProgress): String? {
    val count = "${run.done}/${run.total}"
    return when {
        run.total > 1 && count.length <= 7 -> count
        run.percent >= 0 -> "${run.percent.coerceAtMost(100)}%"
        else -> null
    }
}

/**
 * Asks Android 16 and later to show this progress as a Live Update: a chip in
 * the status bar and a bar with one part per song, up to [MAX_PARTS].
 */
internal fun NotificationCompat.Builder.asLiveUpdate(run: RunProgress): NotificationCompat.Builder {
    setRequestPromotedOngoing(true)
    liveChipText(run)?.let(::setShortCriticalText)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
        val parts = if (run.total in 2..MAX_PARTS) run.total else 1
        val style = NotificationCompat.ProgressStyle()
            .setProgressIndeterminate(run.percent < 0)
            .setProgress(run.percent.coerceIn(0, 100) * parts)
        repeat(parts) { style.addProgressSegment(NotificationCompat.ProgressStyle.Segment(100)) }
        setStyle(style)
    }
    return this
}

private const val MAX_PARTS = 12
