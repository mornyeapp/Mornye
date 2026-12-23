package com.zarz.mornye

import androidx.core.app.NotificationCompat

/** Whether a download run moves on by itself; a waiting one is not live. */
internal fun isLiveDownloadStatus(status: String): Boolean =
    status == "preparing" || status == "downloading" || status == "finalizing"

/** User-started work worth following; a scan may start by itself. */
internal fun isLiveWorkKind(kind: String): Boolean =
    kind.startsWith("batch_") || kind == "app_update" || kind == "podcast_download"

/**
 * Asks Android 16 and later to show this progress as a Live Update: a status
 * bar chip with [percent], or only the icon while it is negative.
 */
internal fun NotificationCompat.Builder.asLiveUpdate(percent: Int): NotificationCompat.Builder {
    setRequestPromotedOngoing(true)
    if (percent >= 0) setShortCriticalText("${percent.coerceAtMost(100)}%")
    return this
}
