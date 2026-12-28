package com.zarz.mornye

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.RectF
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

/** How one downloads widget looks; an unconfigured one inherits the choices saved before. */
internal data class DownloadWidgetStyle(
    /** "system" for the wallpaper's colours (plain ones in the Mornye look), "artwork" for the cover's, or "dark". */
    val theme: String = "system",
    val transparency: Int = 0,
    /** A [CoverShape], or empty for the one chosen in the app. */
    val shape: String = "",
) {
    fun save(prefs: SharedPreferences, id: Int) {
        prefs.edit().putString("theme_$id", theme).putInt("clear_$id", transparency.coerceIn(0, 100))
            .putString("shape_$id", shape).apply()
    }

    companion object {
        /** In the [mornye] look a widget nobody chose colours for takes the cover's. */
        fun read(prefs: SharedPreferences, id: Int, mornye: Boolean): DownloadWidgetStyle {
            val key = if (prefs.contains("theme_$id")) id else PlayerWidgetStyle.DEFAULTS
            return DownloadWidgetStyle(
                prefs.getString("theme_$key", null) ?: if (mornye) "artwork" else "system",
                prefs.getInt("clear_$key", 0).coerceIn(0, 100),
                prefs.getString("shape_$key", null).orEmpty(),
            )
        }
    }
}

/**
 * Home-screen widget with the run of downloads, and with the latest songs
 * once it is over. Updated only on discrete events (track transition, status
 * change, throttled progress ticks) from DownloadService, never per progress
 * byte, to respect battery discipline. The last state is persisted so
 * launcher-driven refreshes (reboot, resize) render without the service.
 */
class DownloadQueueWidgetProvider : AppWidgetProvider() {

    override fun onEnabled(context: Context) {
        preferences(context).edit().putBoolean(KEY_ENABLED, true).apply()
    }

    override fun onDisabled(context: Context) {
        preferences(context).edit().putBoolean(KEY_ENABLED, false).apply()
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val editor = preferences(context).edit()
        ids.forEach { editor.remove("theme_$it").remove("clear_$it").remove("shape_$it") }
        editor.apply()
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isNotEmpty()) preferences(context).edit().putBoolean(KEY_ENABLED, true).apply()
        renderLater(context, ids.copyOf())
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        renderLater(context, intArrayOf(id))
    }

    private fun renderLater(context: Context, ids: IntArray) {
        val app = context.applicationContext
        val pending = goAsync()
        executor.execute {
            try {
                update(app, ids)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private val executor = Executors.newSingleThreadExecutor { task ->
            Thread(task, "mornye-download-widget").apply { isDaemon = true }
        }
        private const val KEY_ENABLED = "enabled"
        private const val KEY_RUN = "run"
        private const val KEY_ADDED = "added"
        private const val KEY_ADDED_COUNT = "added_count"
        private const val KEPT_SONGS = 6

        /** A run paused outside the app is forgotten after a day. */
        private const val PAUSED_FOR_MS = 24 * 60 * 60 * 1000L

        internal fun preferences(context: Context): SharedPreferences =
            context.getSharedPreferences("download_widget_state", Context.MODE_PRIVATE)

        internal fun installed(context: Context): IntArray = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, DownloadQueueWidgetProvider::class.java))

        /** Shows [moment] on every downloads widget, or that nothing is running. */
        internal fun push(context: Context, moment: DownloadMoment?) {
            val app = context.applicationContext
            // Most users never add the optional launcher widget. Keep the
            // download hot path free of AppWidget IPC and preference writes
            // for those users.
            if (!preferences(app).getBoolean(KEY_ENABLED, false)) return
            executor.execute {
                val ids = installed(app)
                val editor = preferences(app).edit()
                if (ids.isEmpty()) editor.putBoolean(KEY_ENABLED, false)
                if (moment == null) editor.remove(KEY_RUN) else editor.putString(KEY_RUN, encode(moment))
                editor.apply()
                if (ids.isNotEmpty()) update(app, ids)
            }
        }

        /** Remembers the [songs] that have just come in, the latest last. */
        internal fun added(context: Context, songs: List<RunSong>) {
            if (songs.isEmpty()) return
            val app = context.applicationContext
            executor.execute {
                val latest = songs.asReversed().distinctBy { it.cover }.take(KEPT_SONGS)
                preferences(app).edit().putString(KEY_ADDED, RunSongs(latest).toJson())
                    .putInt(KEY_ADDED_COUNT, songs.size).apply()
                val ids = installed(app)
                if (ids.isNotEmpty()) update(app, ids)
            }
        }

        /** Draws every downloads widget again, with colours or covers that have changed. */
        internal fun redraw(context: Context) {
            val app = context.applicationContext
            executor.execute {
                val ids = installed(app)
                if (ids.isNotEmpty()) update(app, ids)
            }
        }

        private fun encode(moment: DownloadMoment): String = JSONObject()
            .put("title", moment.title).put("artist", moment.artist).put("status", moment.status)
            .put("done", moment.run.done).put("total", moment.run.total).put("percent", moment.run.percent)
            .put("part", moment.part.toDouble()).put("paused", moment.paused).put("left", moment.left ?: -1L)
            .put("size", moment.size).put("songs", moment.songs.toJson()).put("at", System.currentTimeMillis())
            .toString()

        /** The stored run, unless what ran it is gone. */
        private fun moment(context: Context): DownloadMoment? {
            val text = preferences(context).getString(KEY_RUN, null) ?: return null
            val values = runCatching { JSONObject(text) }.getOrNull() ?: return null
            val paused = values.optBoolean("paused")
            if (!paused && !DownloadService.isServiceRunning()) return null
            if (paused && System.currentTimeMillis() - values.optLong("at") > PAUSED_FOR_MS) return null
            return DownloadMoment(
                title = values.optString("title"),
                artist = values.optString("artist"),
                status = values.optString("status"),
                run = RunProgress(values.optInt("done"), values.optInt("total", 1), values.optInt("percent", -1)),
                part = values.optDouble("part", -1.0).toFloat(),
                songs = RunSongs.parse(values.optString("songs")),
                paused = paused,
                left = values.optLong("left", -1).takeIf { it >= 0 },
                size = values.optString("size"),
            )
        }

        private fun update(context: Context, ids: IntArray) {
            val manager = AppWidgetManager.getInstance(context)
            val mornye = OutsideLook.read(context).mornye
            for (id in ids) {
                val (width, height) = PlayerWidgetProvider.dimensions(context, manager, id, height = 72)
                val owned = mutableListOf<Bitmap>()
                val style = DownloadWidgetStyle.read(preferences(context), id, mornye)
                manager.updateAppWidget(id, render(context, style, width, height, owned) { redraw(context) })
                owned.forEach(Bitmap::recycle)
            }
        }

        /** [loaded] runs when a cover that was missing is there. */
        internal fun render(
            context: Context, style: DownloadWidgetStyle, width: Int, height: Int,
            owned: MutableList<Bitmap>?, loaded: () -> Unit,
        ): RemoteViews {
            val prefs = preferences(context)
            val moment = moment(context)
            val added = RunSongs.parse(prefs.getString(KEY_ADDED, null)).songs
            val count = prefs.getInt(KEY_ADDED_COUNT, 0)
            val cover = { source: String ->
                OutsideCovers.stored(context, source) ?: OutsideCovers.get(context, source, loaded)
            }
            val (press, pressLabel) = action(context, moment, count)
            val look = OutsideLook.read(context)
            if (look.mornye) {
                return MornyeDownloads.render(context, moment, added, count, press, style, width, height, owned, cover)
            }
            val source = if (moment != null) {
                moment.songs.now?.cover ?: moment.songs.album?.cover.orEmpty()
            } else {
                added.firstOrNull()?.cover.orEmpty()
            }
            val first = cover(source)
            val tones = DrawnWidget.tones(context, style.theme, first?.seed ?: OutsideArt.BRAND)
            val shape = CoverShape.parse(style.shape) ?: look.shape
            val views = RemoteViews(context.packageName, R.layout.widget_covers)
            DrawnWidget.background(views, tones.card, tones.on, style.transparency)
            val w = width.toFloat()
            val h = height.toFloat()
            val all = Box(0f, 0f, w, h)
            val scene = Scene(context, moment, added, first, cover, shape, tones, w, h)
            val pour = moment?.let {
                val color = ColorUtils.setAlphaComponent(tones.tonal, playerWidgetBackgroundAlpha(style.transparency))
                DrawnWidget.pour(context, w, h, scene.filled, if (it.moves) 6f else 0f, color)
            }
            pour?.let { owned?.add(it) }
            DrawnWidget.fill(views, R.id.player_widget_pour, pour)
            val picture = DrawnWidget.stage(context, views, all, draw = scene::draw)
            owned?.add(picture)

            val slim = !scene.row && w < 250
            views.setTextViewText(R.id.player_widget_title, title(context, moment, added))
            val text = text(context, moment, count, scene.row, slim)
            views.setTextViewText(R.id.player_widget_artist, text)
            views.setViewVisibility(R.id.player_widget_artist, if (text.isEmpty()) View.GONE else View.VISIBLE)
            views.setTextColor(R.id.player_widget_title, tones.on)
            views.setTextColor(R.id.player_widget_artist, tones.soft)
            DrawnWidget.textSize(context, views, R.id.player_widget_title, if (scene.row) 16f else if (slim) 17f else 20f)
            DrawnWidget.textSize(context, views, R.id.player_widget_artist, if (scene.row || slim) 13f else 14f)
            DrawnWidget.place(context, views, R.id.player_widget_text, scene.text, all)

            scene.action?.let { place ->
                DrawnWidget.place(context, views, R.id.player_widget_play_box, place, all)
                views.setOnClickPendingIntent(R.id.player_widget_play, press)
                views.setContentDescription(R.id.player_widget_play, context.getString(pressLabel))
            }
            views.setOnClickPendingIntent(R.id.player_widget_root, context.downloadsContentIntent())
            return views
        }

        private fun action(context: Context, moment: DownloadMoment?, count: Int): Pair<PendingIntent, Int> = when {
            moment == null ->
                context.noticeIntent(DownloadNotices.link(count), "play") to R.string.download_notification_play
            moment.paused ->
                context.workControlIntent(WorkControlReceiver.ACTION_RESUME) to R.string.download_notification_resume
            else -> context.workControlIntent(WorkControlReceiver.ACTION_PAUSE) to R.string.download_notification_pause
        }

        private fun title(context: Context, moment: DownloadMoment?, added: List<RunSong>): String = when {
            moment != null -> moment.title.ifEmpty { context.getString(R.string.download_widget_downloading) }
            added.isNotEmpty() -> context.getString(R.string.download_widget_added)
            else -> context.getString(R.string.download_widget_name)
        }

        private fun text(context: Context, moment: DownloadMoment?, count: Int, row: Boolean, slim: Boolean): String {
            if (moment == null) {
                if (count == 0) return context.getString(R.string.download_widget_idle)
                val songs = if (slim) R.plurals.download_widget_songs else R.plurals.download_widget_ready
                return context.resources.getQuantityString(songs, count, count)
            }
            val run = moment.run
            val at = runHeader(context, run)
            val stopped = when {
                moment.paused -> context.getString(R.string.download_widget_paused)
                else -> DownloadNotices.reason(context, moment)
            }
            if (stopped != null) {
                val waiting = if (slim) null else DownloadNotices.waiting(context, run.total - run.done)
                return listOfNotNull(stopped, waiting).joinToString(" · ")
            }
            val artist = moment.artist.takeIf { it.isNotEmpty() && !slim && !row }
            val left = if (row) DownloadNotices.timeLeft(context, moment) else null
            return listOfNotNull(artist, at, left).joinToString(" · ")
        }
    }

    /** What one widget shows and where, in dp. */
    private class Scene(
        private val context: Context,
        private val moment: DownloadMoment?,
        private val added: List<RunSong>,
        private val first: CoverArt?,
        private val cover: (String) -> CoverArt?,
        private val shape: CoverShape,
        private val tones: Tones,
        private val width: Float,
        private val height: Float,
    ) {
        val row = height < 130
        private val slim = !row && width < 250
        private val radius = if (row) min(28f, height / 2 - 6) else if (slim) 24f else 28f

        /** Pulled tall, the covers grow and lie in the middle instead of at the bottom. */
        private val tall = height > 300
        private val big = min(height * if (slim) 0.25f else 0.29f, if (tall) max(58f, width * 0.2f) else 58f)
        private val middle = if (tall) (64 + height) / 2 else height - 14 - big

        /** Where the round button is, or null when there is nothing to do. */
        val action: Box? = when {
            moment == null && added.isEmpty() -> null
            row -> Box.around(width - 12 - radius, height / 2, radius)
            else -> Box.around(width - 14 - radius, height - 14 - radius, radius)
        }
        val text: Box = if (row) {
            Box(height + 4, height / 2 - 19, width - if (action == null) 14 else 80, height)
        } else {
            Box(if (slim) 16f else 18f, if (slim) 14f else 16f, width - 14, height)
        }

        /** Where the covers end, clear of the button. */
        private val end = if (tall && middle + big < height - radius * 2 - 20) width - 14 else width - radius * 2 - 24
        private val part = moment?.part?.coerceIn(0f, 1f) ?: 0f

        /** How much of the width the colour behind fills; it ends under the cover of the song coming in. */
        val filled: Float get() = if (row) part else (14 + big + (end - 14 - 2 * big) * part) / width

        fun draw(canvas: Canvas) {
            canvas.save()
            canvas.clipPath(OutsideArt.card(RectF(0f, 0f, width, height), DrawnWidget.corner(context)))
            when {
                row -> {
                    val size = (height - 16) / 2
                    if (first == null && moment == null && added.isEmpty()) {
                        val outline = shape.path(SoftShape.COOKIE9, 8 + size, height / 2, size)
                        canvas.drawPath(outline, OutsideArt.fill(tones.tonal))
                        OutsideArt.icon(
                            context, canvas, R.drawable.ic_widget_download, 8 + size, height / 2, size, tones.onTonal,
                        )
                    } else {
                        put(canvas, first, SoftShape.COOKIE9, 8 + size, height / 2, size)
                    }
                }
                moment != null -> drawRunRow(
                    context, canvas, moment.songs, moment.run, part, shape, tones,
                    from = 14f, to = end, y = middle, big = big, small = big * 0.52f, cover = cover,
                )
                else -> drawAdded(canvas)
            }
            canvas.restore()
            val icon = when {
                moment == null -> R.drawable.ic_widget_play
                moment.paused -> R.drawable.ic_widget_download
                else -> R.drawable.ic_widget_pause
            }
            action?.let { DrawnWidget.button(context, canvas, icon, it, shape, SoftShape.COOKIE9, tones, 24f) }
        }

        private fun put(canvas: Canvas, cover: CoverArt?, soft: SoftShape, x: Float, y: Float, radius: Float) =
            OutsideArt.cover(context, canvas, cover, shape.path(soft, x, y, radius), x, y, radius)

        /** The latest songs side by side, the last one in front the largest. */
        private fun drawAdded(canvas: Canvas) {
            val room = end - 16
            val fits = if (room < 150) 2 else max(3, (room / 70).toInt() + 1)
            val songs = added.take(min(sizes.size, fits))
            if (songs.isEmpty()) return
            val total = songs.indices.sumOf { sizes[it] * 2.0 }.toFloat()
            val unit = min(big, (room - 6 * (songs.size - 1)) / total)
            var x = 16f
            songs.forEachIndexed { index, song ->
                val size = unit * sizes[index]
                val shift = if (index == 0) 0f else (unit - size) * 0.75f * if (index % 2 == 1) -1 else 1
                put(canvas, cover(song.cover), shapes[index % shapes.size], x + size, middle + shift, size)
                x += size * 2 + 6
            }
        }

        private companion object {
            val sizes = floatArrayOf(1f, 0.62f, 0.74f, 0.56f, 0.68f, 0.6f)
            val shapes = listOf(SoftShape.COOKIE9) + SoftShape.others
        }
    }
}
