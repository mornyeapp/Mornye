package com.zarz.mornye

import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import androidx.core.app.NotificationCompat
import kotlin.math.min

/** What a run of downloads looks like right now, for its notification and widget. */
internal data class DownloadMoment(
    val title: String,
    val artist: String,
    val status: String,
    val run: RunProgress,
    /** From 0 to 1 of the whole run, or less than 0 while nobody knows. */
    val part: Float,
    val songs: RunSongs,
    val paused: Boolean = false,
    /** Milliseconds until it is done, when that can be guessed. */
    val left: Long? = null,
    /** "3.1 / 8.4 MB" for a song nobody knows more about. */
    val size: String = "",
) {
    val moves: Boolean get() = !paused && isLiveDownloadStatus(status)
}

/** The words and pictures of the notifications about downloads. */
internal object DownloadNotices {
    const val CHANNEL_ID = "download_channel"
    const val ALERT_CHANNEL_ID = "download_alerts_v1"
    const val RESULT_ID = 1

    /** The latest run, for what stays after a pause. */
    @Volatile var latest: DownloadMoment? = null

    /** A NotificationLink in Dart: the page with the downloads, the newest [count] of which just came in. */
    fun link(count: Int) = """{"kind":"page","page":"downloads","count":$count}"""

    /** Why the run stands still, or null while it does not. */
    fun reason(context: Context, moment: DownloadMoment): String? = when (moment.status) {
        "verification_required" -> context.getString(R.string.download_notification_verify)
        "rate_limited" -> context.getString(R.string.download_notification_rate_limited)
        "waiting_wifi" -> context.getString(R.string.download_notification_wifi)
        else -> null
    }

    fun timeLeft(context: Context, moment: DownloadMoment): String? =
        moment.left?.let { context.getString(R.string.download_notification_left, playerWidgetClock(it)) }

    fun waiting(context: Context, songs: Int): String =
        context.resources.getQuantityString(R.plurals.download_notification_waiting, songs, songs)

    private fun detail(context: Context, moment: DownloadMoment): String {
        if (moment.paused) return waiting(context, moment.run.total - moment.run.done)
        reason(context, moment)?.let { return it }
        val about = moment.artist.ifEmpty { moment.size }.ifEmpty {
            when (moment.status) {
                "finalizing" -> context.getString(R.string.download_notification_finalizing)
                "preparing" -> context.getString(R.string.download_notification_preparing)
                else -> ""
            }
        }
        return listOfNotNull(about.ifEmpty { null }, timeLeft(context, moment)).joinToString(" · ")
    }

    /** The notification of a run; [again] runs when a cover it lacked is there. */
    fun running(
        context: Context,
        moment: DownloadMoment,
        oplusActions: List<OplusCapsuleAction> = emptyList(),
        again: () -> Unit,
    ): NotificationCompat.Builder {
        val look = OutsideLook.read(context)
        val run = moment.run
        val songs = moment.songs
        val cover = { source: String -> OutsideCovers.get(context, source, again) }
        val now = cover(songs.now?.cover ?: songs.album?.cover.orEmpty())
        val stopped = when {
            moment.paused || moment.status == "rate_limited" || moment.status == "verification_required" ->
                R.drawable.ic_widget_pause
            moment.status == "waiting_wifi" -> R.drawable.ic_notification_wifi
            else -> 0
        }
        val color = if (look.coverColors) now?.seed ?: OutsideArt.BRAND else OutsideArt.BRAND
        val short = run.total in 2..RunSongs.WHOLE
        val bar = RunBar(
            part = moment.part,
            color = color,
            tracker = NoticePictures.cover(context, now, look.shape, side = 32f, mark = stopped),
            parts = when {
                short && look.coverColors && songs.songs.size == run.total ->
                    songs.songs.map { cover(it.cover)?.seed ?: OutsideArt.BRAND }
                short -> List(run.total) { color }
                else -> emptyList()
            },
            still = !moment.moves,
            row = if (run.total < 2 || songs.songs.isEmpty()) null else { canvas, width, tones ->
                drawRunRow(context, canvas, songs, run, moment.part, look.shape, tones, 0f, width, 30f, 27f, 16f, cover)
            },
        )
        val title = if (moment.paused) {
            context.getString(R.string.download_notification_paused)
        } else {
            moment.title.ifEmpty { context.getString(R.string.download_widget_downloading) }
        }
        val header = runHeader(context, run)
        return OutsideNotices.builder(context, CHANNEL_ID)
            .setContentIntent(context.downloadsContentIntent())
            .showRun(
                context, title, detail(context, moment), NoticePictures.cover(context, now, look.shape), bar,
                live = moment.moves, chip = liveChipText(run, look.count),
                subText = header,
                oplusActions = oplusActions,
            )
            .setSubText(header)
            .setShowWhen(false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
    }

    /** What stays after a pause outside the app; 0 [songs] when only the app can go on. */
    fun paused(context: Context, songs: Int): NotificationCompat.Builder =
        OutsideNotices.builder(context, CHANNEL_ID)
            .setContentIntent(context.downloadsContentIntent())
            .setContentTitle(context.getString(R.string.download_notification_paused))
            .setContentText(
                if (songs > 0) waiting(context, songs) else context.getString(R.string.download_notification_open),
            )
            .setLargeIcon(waitingCover(context))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)

    private fun waitingCover(context: Context): Bitmap {
        val song = latest?.songs?.let { it.now ?: it.waiting.firstOrNull() }
        val cover = song?.let { OutsideCovers.get(context, it.cover) }
        return NoticePictures.cover(context, cover, OutsideLook.read(context).shape, mark = R.drawable.ic_widget_pause)
    }

    /** "Low Tide, Second Window and 7 more". */
    private fun names(context: Context, titles: List<String>): String = when (titles.size) {
        0 -> ""
        1 -> titles[0]
        2 -> context.getString(R.string.download_notification_two, titles[0], titles[1])
        else -> context.resources.getQuantityString(
            R.plurals.download_notification_more, titles.size - 2, titles[0], titles[1], titles.size - 2,
        )
    }

    /** Tells that a run is over: [done] came in, [lost] did not. */
    fun showDone(context: Context, done: List<RunSong>, lost: List<RunSong>) {
        DownloadQueueWidgetProvider.added(context, done)
        val look = OutsideLook.read(context)
        if (!look.downloads || (done.isEmpty() && lost.isEmpty())) return
        OutsideNotices.post(context, RESULT_ID) { app, cover -> done(app, done, lost, look, cover) }
    }

    private fun done(
        context: Context, done: List<RunSong>, lost: List<RunSong>, look: OutsideLook, cover: (String) -> CoverArt?,
    ): NotificationCompat.Builder {
        val res = context.resources
        val first = (done + lost).first()
        val album = done.size > 1 && lost.isEmpty() && first.album.isNotEmpty() && done.all { it.album == first.album }
        val title = when {
            done.isEmpty() -> res.getQuantityString(R.plurals.download_notification_none, lost.size, lost.size)
            lost.isNotEmpty() ->
                res.getQuantityString(R.plurals.download_notification_partly, done.size, done.size, lost.size)
            album -> context.getString(R.string.download_notification_ready, first.album)
            done.size == 1 -> context.getString(R.string.download_notification_ready, first.title)
            else -> res.getQuantityString(R.plurals.download_notification_done, done.size, done.size)
        }
        val text = when {
            done.isEmpty() -> names(context, lost.map { it.title })
            lost.isNotEmpty() ->
                context.getString(R.string.download_notification_lost, names(context, lost.map { it.title }))
            album && done.all { it.artist == first.artist } ->
                res.getQuantityString(R.plurals.download_notification_album, done.size, done.size, first.artist)
            done.size == 1 -> first.artist
            else -> names(context, done.map { it.title })
        }
        val covers = done.map { it.cover }.filter { it.isNotEmpty() }.distinct()
        val builder = OutsideNotices.builder(context, ALERT_CHANNEL_ID)
            .setContentIntent(context.downloadsContentIntent())
            .setContentTitle(title)
            .setContentText(text)
            .setLargeIcon(
                if (covers.size > 1) NoticePictures.pile(context, covers.take(3).map(cover), look.shape)
                else NoticePictures.cover(context, cover(first.cover), look.shape),
            )
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
        alert(builder)
        if (look.pictures && covers.isNotEmpty()) {
            val missing = lost.map { it.cover }.filter { it.isNotEmpty() && it !in covers }.distinct().take(2)
            val picture = if (covers.size > 1) {
                NoticePictures.poster(context, covers.take(10).map(cover), missing.map(cover), look)
            } else {
                NoticePictures.disc(context, cover(covers.first()), look)
            }
            builder.setStyle(
                NotificationCompat.BigPictureStyle().bigPicture(picture).bigLargeIcon(null as Bitmap?).setSummaryText(text),
            )
        }
        fun button(label: Int, id: String) =
            builder.addAction(0, context.getString(label), context.noticeIntent(link(done.size), id))
        if (lost.isNotEmpty()) button(R.string.download_notification_retry, "retry")
        if (done.isNotEmpty()) button(R.string.download_notification_play, "play")
        if (lost.isEmpty()) button(R.string.download_notification_show, "open")
        return builder
    }

    /** [songs] wait until the person passes a check that [open] leads to. */
    fun verification(context: Context, songs: Int, open: PendingIntent): NotificationCompat.Builder {
        val count = songs.coerceAtLeast(1)
        return OutsideNotices.builder(context, ALERT_CHANNEL_ID)
            .setContentTitle(context.getString(R.string.download_notification_verify_title))
            .setContentText(
                context.resources.getQuantityString(R.plurals.download_notification_verify_hint, count, count),
            )
            .setLargeIcon(waitingCover(context))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_ERROR)
            .addAction(0, context.getString(R.string.download_notification_check), open)
            .also(::alert)
    }

    /** Before Android 8 no channel says that this one makes a sound. */
    private fun alert(builder: NotificationCompat.Builder) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            builder.setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_VIBRATE)
        }
    }

    /** Milliseconds rounded so that the time does not change with every step. */
    fun steadyLeft(left: Long): Long {
        val seconds = left / 1000
        val step = when {
            seconds < 60 -> 1L
            seconds < 600 -> 5L
            else -> 60L
        }
        return min(seconds / step * step, 359_999) * 1000
    }
}

/** "4 of 9" for several, else "43%". */
internal fun runHeader(context: Context, run: RunProgress): String? = when {
    run.total > 1 -> context.getString(R.string.download_notification_at, run.at, run.total)
    run.percent >= 0 -> "${run.percent}%"
    else -> null
}
