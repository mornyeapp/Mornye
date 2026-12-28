package com.zarz.mornye

import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.widget.RemoteViews

/** What the downloads widget says in the Mornye look: the run, or else the songs that came in. */
internal object MornyeDownloads {
    /** [press] is what the button does, and [count] songs came in with [added]. */
    fun render(
        context: Context, moment: DownloadMoment?, added: List<RunSong>, count: Int, press: PendingIntent,
        style: DownloadWidgetStyle, width: Int, height: Int, owned: MutableList<Bitmap>?, cover: (String) -> CoverArt?,
    ): RemoteViews {
        val reason = moment?.takeIf { !it.paused }?.let { DownloadNotices.reason(context, it) }
        val follow = if (moment != null) moment.songs.waiting else added.drop(1)
        val nothing = moment == null && added.isEmpty()
        val plan = MornyePlan(
            width.toFloat(), height.toFloat(), follow.size, action = !nothing,
            // Why the run stands still is said where a row has its bar.
            bar = moment != null && (reason == null || height >= 130), bare = true, mirrored = MornyeWidget.rtl(context),
        )
        val now = if (moment != null) {
            running(context, moment, reason, plan, cover)
        } else {
            over(context, added, count, plan, cover)
        }
        val button = when {
            nothing -> null
            moment == null -> MornyeButton(R.drawable.ic_mornye_play, context.getString(R.string.download_notification_play), press)
            moment.paused ->
                MornyeButton(R.drawable.ic_widget_download, context.getString(R.string.download_notification_resume), press)
            else -> MornyeButton(R.drawable.ic_mornye_pause, context.getString(R.string.download_notification_pause), press)
        }
        val head = context.getString(if (moment != null) R.string.player_widget_next_songs else R.string.download_widget_added)
        val rows = follow.take(plan.rows.size).map { MornyeEntry(it.title, it.artist, cover(it.cover)) }
        val colors = MornyeColors.of(context, style.theme, now.cover?.seed ?: OutsideArt.BRAND, idle = nothing)
        return MornyeWidget.render(
            context, plan, MornyeCard(now, button, head, rows, moment?.part ?: 0f), colors, CoverShape.parse(style.shape),
            style.transparency, owned,
        ).apply { setOnClickPendingIntent(R.id.player_widget_root, context.downloadsContentIntent()) }
    }

    private fun running(
        context: Context, moment: DownloadMoment, reason: String?, plan: MornyePlan, cover: (String) -> CoverArt?,
    ): MornyeEntry {
        val run = moment.run
        val state = context.getString(
            when {
                moment.paused -> R.string.download_widget_paused
                reason != null -> R.string.download_widget_waiting
                else -> R.string.download_widget_running
            },
        )
        val row = plan.form == MornyePlan.Form.ROW
        val label = if (row) listOfNotNull(state, runHeader(context, run)).joinToString(" · ") else state
        val text = when {
            reason != null -> reason
            moment.paused -> DownloadNotices.waiting(context, run.total - run.done)
            run.total > 1 -> context.resources.getQuantityString(R.plurals.download_widget_of, run.total, run.at, run.total)
            else -> moment.artist.ifEmpty { runHeader(context, run).orEmpty() }
        }
        val title = moment.title.ifEmpty { context.getString(R.string.download_widget_downloading) }
        return MornyeEntry(title, text, cover(moment.songs.now?.cover ?: moment.songs.album?.cover.orEmpty()), label, sentence = true)
    }

    private fun over(
        context: Context, added: List<RunSong>, count: Int, plan: MornyePlan, cover: (String) -> CoverArt?,
    ): MornyeEntry {
        val song = added.firstOrNull() ?: return MornyeEntry(
            context.getString(R.string.download_widget_name), context.getString(R.string.download_widget_idle), null,
            sentence = true,
        )
        val more = count - 1
        val text = if (more < 1) song.artist else context.resources.getQuantityString(R.plurals.download_widget_more, more, more)
        // The band says it already.
        val label = if (plan.rows.isEmpty()) context.getString(R.string.download_widget_added) else ""
        return MornyeEntry(song.title, text, cover(song.cover), label, sentence = more > 0)
    }
}
