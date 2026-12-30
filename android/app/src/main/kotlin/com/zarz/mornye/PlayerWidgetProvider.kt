package com.zarz.mornye

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The player widget's layouts, by the room a launcher gives it. The last
 * three are the classic look, which has no progress line or extras.
 */
internal enum class PlayerWidgetSize {
    IMMERSIVE, WIDE, NARROW, TALL, COVER, MINI, STRIP, STRIP_STACKED, STRIP_LOW, TINY,
    CLASSIC_WIDE, CLASSIC_TALL, CLASSIC_COMPACT,
}

/** The widget's stored look; Covers is the default. */
internal const val PLAYER_WIDGET_COVERS = "covers"
internal const val PLAYER_WIDGET_CLASSIC = "classic"
internal const val PLAYER_WIDGET_DETAILED = "progress"

/**
 * The look for a [stored] value. "detailed" was saved for every widget that
 * was styled while Detailed was the default, so it names the default still.
 */
internal fun playerWidgetLook(stored: String?): String = when (stored) {
    PLAYER_WIDGET_CLASSIC, PLAYER_WIDGET_DETAILED -> stored
    else -> PLAYER_WIDGET_COVERS
}

/** From this width in dp a single row has room for previous, play and next. */
internal const val PLAYER_WIDGET_ROW_WIDTH = 230

/** Whether a [width] by [height] dp widget is a single row with all three buttons. */
internal fun playerWidgetIsRow(width: Int, height: Int): Boolean =
    width >= PLAYER_WIDGET_ROW_WIDTH && height < 130

/** The smallest side, in dp, the classic look was made for. */
internal const val PLAYER_WIDGET_CLASSIC_MIN = 120

/**
 * The classic look's three layouts. Shorter than [PLAYER_WIDGET_CLASSIC_MIN]
 * the wide row has no room, so the filled cover takes it.
 */
internal fun playerWidgetClassicSize(width: Int, height: Int): PlayerWidgetSize = when {
    width >= 340 && height in PLAYER_WIDGET_CLASSIC_MIN until 240 -> PlayerWidgetSize.CLASSIC_WIDE
    width >= 200 && height >= 240 -> PlayerWidgetSize.CLASSIC_TALL
    else -> PlayerWidgetSize.CLASSIC_COMPACT
}

/** The classic filled cover's padding in dp, less where its play button of [play] dp would not fit. */
internal fun playerWidgetClassicPadding(width: Int, height: Int, play: Int = 52): Int =
    ((minOf(width, height) - play) / 2).coerceIn(0, 12)

/** How far a [width] by [height] dp widget shrinks to fit the settings sheet's preview. */
internal fun playerWidgetPreviewScale(width: Int, height: Int, maxWidth: Int, maxHeight: Int): Float =
    minOf(1f, maxWidth / width.toFloat(), maxHeight / height.toFloat())

/** The layout for a widget with the stored [look] at [width] by [height] dp. */
internal fun playerWidgetLayoutSize(look: String?, width: Int, height: Int): PlayerWidgetSize =
    if (look == PLAYER_WIDGET_CLASSIC) playerWidgetClassicSize(width, height) else playerWidgetSize(width, height)

/**
 * [width] and [height] in dp. Every shape a launcher allows lands on one of
 * these layouts: a single column is a square cover, a single row a strip.
 */
internal fun playerWidgetSize(width: Int, height: Int): PlayerWidgetSize = when {
    width < 130 -> PlayerWidgetSize.TINY
    playerWidgetIsRow(width, height) -> when {
        width >= 340 -> PlayerWidgetSize.STRIP
        height >= 80 -> PlayerWidgetSize.STRIP_STACKED
        else -> PlayerWidgetSize.STRIP_LOW
    }
    height < 130 -> PlayerWidgetSize.MINI
    height >= 330 && width >= 250 -> PlayerWidgetSize.IMMERSIVE
    height < 240 && width >= 340 -> PlayerWidgetSize.WIDE
    height < 240 && width >= 230 -> PlayerWidgetSize.NARROW
    height >= 240 && width >= 200 -> PlayerWidgetSize.TALL
    width >= 160 -> PlayerWidgetSize.COVER
    else -> PlayerWidgetSize.MINI
}

private val progressSizes = setOf(
    PlayerWidgetSize.IMMERSIVE, PlayerWidgetSize.WIDE, PlayerWidgetSize.NARROW,
    PlayerWidgetSize.TALL, PlayerWidgetSize.STRIP, PlayerWidgetSize.STRIP_STACKED,
)
private val timedSizes = setOf(PlayerWidgetSize.IMMERSIVE, PlayerWidgetSize.WIDE, PlayerWidgetSize.TALL)
private val stripSizes = setOf(PlayerWidgetSize.STRIP, PlayerWidgetSize.STRIP_STACKED, PlayerWidgetSize.STRIP_LOW)

/** Whether [size] at [height] dp has room for its progress line. */
internal fun playerWidgetShowsProgress(size: PlayerWidgetSize, height: Int): Boolean = when (size) {
    PlayerWidgetSize.WIDE, PlayerWidgetSize.NARROW -> height >= 144
    PlayerWidgetSize.STRIP -> height >= 48
    PlayerWidgetSize.STRIP_STACKED -> height >= 96
    else -> size in progressSizes
}

/** Whether [size] at [width] by [height] dp has room for the artist below the title. */
internal fun playerWidgetShowsArtist(size: PlayerWidgetSize, width: Int, height: Int): Boolean = when (size) {
    PlayerWidgetSize.STRIP -> height >= 72
    PlayerWidgetSize.STRIP_STACKED -> height >= 114
    PlayerWidgetSize.STRIP_LOW -> false
    PlayerWidgetSize.CLASSIC_COMPACT -> height >= 80 || !playerWidgetIsRow(width, height)
    else -> true
}

/**
 * Where the song stands at [now], in ms: [position] read at [at], moving at
 * [speed], and kept within [duration] when that is known.
 */
internal fun playerWidgetPosition(position: Long, at: Long, speed: Double, duration: Long, now: Long): Long {
    val moved = if (speed > 0 && now > at) ((now - at) * speed).toLong() else 0L
    val current = (position + moved).coerceAtLeast(0)
    return if (duration > 0) current.coerceAtMost(duration) else current
}

/** "3:07", or "1:02:09" past an hour. */
internal fun playerWidgetClock(ms: Long): String {
    val seconds = ms.coerceAtLeast(0) / 1000
    val hours = seconds / 3600
    return if (hours > 0) {
        String.format(Locale.ROOT, "%d:%02d:%02d", hours, seconds / 60 % 60, seconds % 60)
    } else {
        String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60)
    }
}

private val widgetCommands = setOf("toggle", "next", "previous", "shuffle", "repeat", "favorite")

/** What a button may send: a plain command, "queue:" with a place in it, or "recent:" with an entry's id. */
internal fun isPlayerWidgetCommand(command: String): Boolean {
    val at = command.removePrefix("queue:")
    return command in widgetCommands || (at != command && (at.toIntOrNull() ?: -1) >= 0) ||
        (command.startsWith("recent:") && command != "recent:")
}

/** The background's alpha for a [transparency] in percent. */
internal fun playerWidgetBackgroundAlpha(transparency: Int): Int =
    255 * (100 - transparency.coerceIn(0, 100)) / 100

/** The edge line appears over the first 30 percent and stays faint. */
internal fun playerWidgetRimAlpha(transparency: Int): Int =
    52 * transparency.coerceIn(0, 30) / 30

/** An unconfigured widget inherits the choices saved before the first pin. */
internal data class PlayerWidgetStyle(
    val theme: String,
    val artist: Boolean,
    val transparency: Int,
    val look: String = PLAYER_WIDGET_COVERS,
    /** A [CoverShape], or empty for the one chosen in the app. */
    val shape: String = "",
    /** The Covers layout shows the songs that follow. */
    val next: Boolean = true,
) {
    fun save(prefs: SharedPreferences, id: Int) {
        prefs.edit().putString("theme_$id", theme).putBoolean("artist_$id", artist)
            .putInt("clear_$id", transparency.coerceIn(0, 100)).putString("look_$id", look)
            .putString("shape_$id", shape).putBoolean("next_$id", next).apply()
    }

    companion object {
        // A launcher never assigns this id to an actual widget.
        const val DEFAULTS = AppWidgetManager.INVALID_APPWIDGET_ID

        fun forget(prefs: SharedPreferences, ids: IntArray) {
            val editor = prefs.edit()
            for (id in ids) {
                for (key in listOf("theme", "artist", "clear", "look", "shape", "next")) editor.remove("${key}_$id")
            }
            editor.apply()
        }

        fun read(prefs: SharedPreferences, id: Int): PlayerWidgetStyle {
            val key = if (prefs.contains("theme_$id")) id else DEFAULTS
            return PlayerWidgetStyle(
                prefs.getString("theme_$key", "artwork") ?: "artwork",
                prefs.getBoolean("artist_$key", true),
                prefs.getInt("clear_$key", 0).coerceIn(0, 100),
                playerWidgetLook(prefs.getString("look_$key", null)),
                prefs.getString("shape_$key", null).orEmpty(),
                prefs.getBoolean("next_$key", true),
            )
        }
    }
}

/** Native launcher rendering; audio remains in the app's shared Flutter engine. */
class PlayerWidgetProvider : AppWidgetProvider() {
    override fun onEnabled(context: Context) {
        PlayerWidgetBridge.installedWidgetsChanged(context)
    }

    override fun onDisabled(context: Context) {
        PlayerWidgetBridge.installedWidgetsChanged(context, 0)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val pending = goAsync()
        val appContext = context.applicationContext
        val copy = ids.copyOf()
        widgetExecutor.execute {
            try {
                update(appContext, copy)
            } finally {
                pending.finish()
            }
        }
        PlayerWidgetBridge.installedWidgetsChanged(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val pending = goAsync()
        val appContext = context.applicationContext
        widgetExecutor.execute {
            try {
                update(appContext, intArrayOf(id))
            } finally {
                pending.finish()
            }
        }
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        PlayerWidgetStyle.forget(preferences(context), ids)
        val count = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, PlayerWidgetProvider::class.java))
            .count { it !in ids }
        PlayerWidgetBridge.installedWidgetsChanged(context, count)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != ACTION) return
        val command = intent.getStringExtra(COMMAND) ?: return
        if (!isPlayerWidgetCommand(command)) return
        val pending = goAsync()
        if (!PlayerWidgetBridge.command(command) { pending.finish() }) {
            // A killed process has no audio engine. A widget click may launch
            // the activity to restore the queue and then execute this command.
            val options = if (Build.VERSION.SDK_INT >= 34) {
                ActivityOptions.makeBasic().apply {
                    // Preserve the launch privilege from this widget tap when
                    // the sender is a receiver rather than a visible activity.
                    setPendingIntentBackgroundActivityStartMode(
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
                    )
                }.toBundle()
            } else null
            try {
                launchIntent(context, command).send(context, 0, null, null, null, null, options)
            } catch (error: PendingIntent.CanceledException) {
                Log.w("PlayerWidget", "Widget launch was cancelled", error)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        const val ACTION = "com.zarz.mornye.PLAYER_WIDGET_ACTION"
        const val COMMAND = "player_widget_command"
        private const val DISABLED_ALPHA = 0.38f
        // One thread renders every widget update, so an older frame never lands last.
        internal val widgetExecutor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "MornyePlayerWidget").apply { isDaemon = true }
        }
        fun preferences(context: Context) = context.getSharedPreferences("player_widget", Context.MODE_PRIVATE)

        fun installedCount(context: Context): Int = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, PlayerWidgetProvider::class.java)).size

        fun launchIntent(context: Context, command: String): PendingIntent = PendingIntent.getActivity(
            context, 8100 + command.hashCode(),
            Intent(context, MornyeActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(COMMAND, command)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        fun update(context: Context, ids: IntArray? = null, stateOverride: JSONObject? = null) {
            val manager = AppWidgetManager.getInstance(context)
            val widgets = ids ?: manager.getAppWidgetIds(ComponentName(context, PlayerWidgetProvider::class.java))
            if (widgets.isEmpty()) return
            val prefs = preferences(context)
            val state = stateOverride ?: state(context)
            val cover = cover(context, state)
            for (id in widgets) {
                val (width, height) = dimensions(context, manager, id)
                val style = PlayerWidgetStyle.read(prefs, id)
                val created = mutableListOf<Bitmap>()
                val views = render(
                    context, state, cover, style, width, height, ownedBitmaps = created, loaded = { redraw(context) },
                )
                manager.updateAppWidget(id, views)
                drawn[id] = views.layoutId
                for (bmp in created) {
                    if (bmp !== cover && !bmp.isRecycled) bmp.recycle()
                }
            }
            cover?.recycle()
            PlayerWidgetProgress.sync(context, state)
        }

        /** The layout each widget shows, by its id; only the widget thread asks. */
        private val drawn = HashMap<Int, Int>()

        private val main = Handler(Looper.getMainLooper())
        private var redraw: Runnable? = null

        /** Draws every widget again shortly, once for all covers that load together. */
        fun redraw(context: Context) {
            val app = context.applicationContext
            main.post {
                redraw?.let(main::removeCallbacks)
                redraw = Runnable {
                    widgetExecutor.execute { update(app, stateOverride = PlayerWidgetBridge.latestState(app)) }
                }.also { main.postDelayed(it, 200) }
            }
        }

        /**
         * Sets only the two text lines and the progress line. A lyric line
         * changes every few seconds, and drawing the cover again each time
         * would be wasteful.
         */
        fun updateLight(context: Context, stateOverride: JSONObject? = null) {
            val manager = AppWidgetManager.getInstance(context)
            val widgets = manager.getAppWidgetIds(ComponentName(context, PlayerWidgetProvider::class.java))
            if (widgets.isEmpty()) return
            val state = stateOverride ?: state(context)
            val prefs = preferences(context)
            val now = System.currentTimeMillis()
            val mornye = OutsideLook.read(context).mornye
            for (id in widgets) {
                val (width, height) = dimensions(context, manager, id)
                // The same look as the full update, defaults included.
                val style = PlayerWidgetStyle.read(prefs, id)
                if (style.look == PLAYER_WIDGET_COVERS) {
                    if (mornye) {
                        MornyePlayer.light(context, state)?.let { change(context, manager, id, it) }
                        continue
                    }
                    updateCovers(context, manager, id, state, style, width, height, now, onlyLine = false)
                    continue
                }
                val size = playerWidgetLayoutSize(style.look, width, height)
                val views = RemoteViews(context.packageName, layout(size))
                setText(context, views, state, alone = style.artist && !playerWidgetShowsArtist(size, width, height))
                setProgress(views, state, size, height, now)
                manager.partiallyUpdateAppWidget(id, views)
            }
            PlayerWidgetProgress.sync(context, state)
        }

        /** Moves only the progress lines; false when no widget shows one. */
        fun updateProgress(context: Context, state: JSONObject): Boolean {
            val manager = AppWidgetManager.getInstance(context)
            val prefs = preferences(context)
            val now = System.currentTimeMillis()
            val mornye = OutsideLook.read(context).mornye
            var shown = false
            for (id in manager.getAppWidgetIds(ComponentName(context, PlayerWidgetProvider::class.java))) {
                val (width, height) = dimensions(context, manager, id)
                val style = PlayerWidgetStyle.read(prefs, id)
                if (style.look == PLAYER_WIDGET_COVERS) {
                    // The Mornye look has no line that moves.
                    if (mornye || !CoversWidget.moves(state, style, width, height)) continue
                    shown = true
                    updateCovers(context, manager, id, state, style, width, height, now, onlyLine = true)
                    continue
                }
                val size = playerWidgetLayoutSize(style.look, width, height)
                if (!playerWidgetShowsProgress(size, height)) continue
                shown = true
                val views = RemoteViews(context.packageName, layout(size))
                setProgress(views, state, size, height, now)
                manager.partiallyUpdateAppWidget(id, views)
            }
            return shown
        }

        private fun updateCovers(
            context: Context, manager: AppWidgetManager, id: Int, state: JSONObject, style: PlayerWidgetStyle,
            width: Int, height: Int, now: Long, onlyLine: Boolean,
        ) {
            val created = mutableListOf<Bitmap>()
            val views = CoversWidget.light(context, state, style, width, height, now, onlyLine, created) ?: return
            change(context, manager, id, views)
            created.forEach(Bitmap::recycle)
        }

        /** Android refuses a change made for another layout, as right after the look was changed: then all is drawn again. */
        private fun change(context: Context, manager: AppWidgetManager, id: Int, views: RemoteViews) {
            if (drawn[id] == views.layoutId) manager.partiallyUpdateAppWidget(id, views) else redraw(context)
        }

        /** The width and height in dp a launcher gives widget [id] the way the screen is held. */
        internal fun dimensions(
            context: Context, manager: AppWidgetManager, id: Int, width: Int = 280, height: Int = 150,
        ): Pair<Int, Int> {
            val options = manager.getAppWidgetOptions(id)
            val wide = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
            return if (wide) {
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width) to
                    options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, height)
            } else {
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width) to
                    options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
            }
        }

        private fun layout(size: PlayerWidgetSize) = when (size) {
            PlayerWidgetSize.IMMERSIVE -> R.layout.widget_player_immersive
            PlayerWidgetSize.WIDE -> R.layout.widget_player_wide
            PlayerWidgetSize.NARROW -> R.layout.widget_player_narrow
            PlayerWidgetSize.TALL -> R.layout.widget_player
            PlayerWidgetSize.COVER -> R.layout.widget_player_cover
            PlayerWidgetSize.MINI -> R.layout.widget_player_compact
            PlayerWidgetSize.STRIP -> R.layout.widget_player_strip
            PlayerWidgetSize.STRIP_STACKED -> R.layout.widget_player_strip_stacked
            PlayerWidgetSize.STRIP_LOW -> R.layout.widget_player_strip_low
            PlayerWidgetSize.TINY -> R.layout.widget_player_tiny
            PlayerWidgetSize.CLASSIC_WIDE -> R.layout.widget_player_classic_wide
            PlayerWidgetSize.CLASSIC_TALL -> R.layout.widget_player_classic
            PlayerWidgetSize.CLASSIC_COMPACT -> R.layout.widget_player_classic_compact
        }

        /**
         * The progress line and its times. A song plays on from where Dart
         * last placed it only while the app is running to play it.
         */
        private fun setProgress(views: RemoteViews, state: JSONObject, size: PlayerWidgetSize, height: Int, now: Long) {
            if (size !in progressSizes) return
            val duration = state.optLong("duration")
            if (!playerWidgetShowsProgress(size, height) || duration <= 0 || !state.optBoolean("canPlay")) {
                views.setViewVisibility(R.id.player_widget_progress_row, View.GONE)
                return
            }
            views.setViewVisibility(R.id.player_widget_progress_row, View.VISIBLE)
            val speed = if (PlayerWidgetBridge.live && state.optBoolean("playing")) state.optDouble("speed", 0.0) else 0.0
            val position = playerWidgetPosition(state.optLong("position"), state.optLong("positionAt"), speed, duration, now)
            views.setProgressBar(R.id.player_widget_progress, 1000, (position * 1000 / duration).toInt(), false)
            if (size in timedSizes) {
                views.setTextViewText(R.id.player_widget_elapsed, playerWidgetClock(position))
                views.setTextViewText(R.id.player_widget_duration, playerWidgetClock(duration))
            }
        }

        /** Where the title stands [alone], a lyric line meant for the artist's place takes the title's. */
        internal fun setText(context: Context, views: RemoteViews, state: JSONObject, alone: Boolean = false) {
            val below = alone && state.optBoolean("lyric") && state.optString("title") == state.optString("songTitle")
            views.setTextViewText(
                R.id.player_widget_title,
                state.optString(if (below) "artist" else "title")
                    .ifEmpty { context.getString(R.string.player_widget_name) },
            )
            views.setTextViewText(
                R.id.player_widget_artist,
                if (state.optBoolean("canPlay")) state.optString("artist") else context.getString(R.string.player_widget_empty),
            )
        }

        fun state(context: Context): JSONObject =
            runCatching { JSONObject(preferences(context).getString("state", "{}")!!) }.getOrDefault(JSONObject())

        fun cover(context: Context, state: JSONObject): Bitmap? = if (state.optString("artworkKey").isNotEmpty()) {
            BitmapFactory.decodeFile(File(context.filesDir, "player-widget-cover.png").path)
        } else null

        /** What a button of any layout sends. */
        internal fun commandIntent(context: Context, command: String): PendingIntent = PendingIntent.getBroadcast(
            context, 8200 + command.hashCode(),
            Intent(context, PlayerWidgetProvider::class.java).setAction(ACTION).putExtra(COMMAND, command),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        /**
         * Builds one widget instance; the configuration screen reuses it as a
         * live preview. [loaded] runs when a cover that was missing is there.
         */
        internal fun render(
            context: Context, state: JSONObject, cover: Bitmap?, style: PlayerWidgetStyle, width: Int, height: Int,
            ownedBitmaps: MutableList<Bitmap>? = null, loaded: (() -> Unit)? = null,
        ): RemoteViews = when {
            style.look != PLAYER_WIDGET_COVERS -> render(
                context, state, cover, style.theme, style.artist, width, height, style.transparency, style.look, ownedBitmaps,
            )
            OutsideLook.read(context).mornye ->
                MornyePlayer.render(context, state, cover, style, width, height, ownedBitmaps, loaded)
            else -> CoversWidget.render(context, state, cover, style, width, height, ownedBitmaps, loaded)
        }

        /** The Detailed and Classic layouts. */
        fun render(
            context: Context, state: JSONObject, cover: Bitmap?, theme: String?,
            showArtist: Boolean, width: Int, height: Int,
            transparency: Int = 0,
            look: String? = null,
            ownedBitmaps: MutableList<Bitmap>? = null,
        ): RemoteViews {
            val active = state.optBoolean("canPlay")
            // The stored state may outlive the app that played.
            val playing = PlayerWidgetBridge.live && state.optBoolean("playing")
            val density = context.resources.displayMetrics.density
            val corner = if (Build.VERSION.SDK_INT >= 31) {
                context.resources.getDimension(android.R.dimen.system_app_widget_background_radius)
            } else 28 * density
            val size = playerWidgetLayoutSize(look, width, height)
            val classicCompact = size == PlayerWidgetSize.CLASSIC_COMPACT
            // The classic filled cover has room for the skips in a row alone.
            val classicRow = classicCompact && playerWidgetIsRow(width, height)
            val compact = size == PlayerWidgetSize.COVER || size == PlayerWidgetSize.MINI || classicCompact
            val tiny = size == PlayerWidgetSize.TINY
            val views = RemoteViews(context.packageName, layout(size))
            val colors = palette(context, theme, seed(state))
            views.setInt(R.id.player_widget_background, "setColorFilter", colors.container)
            // The wallpaper shows through the background alone: the cover,
            // the text and the controls stay solid.
            views.setInt(R.id.player_widget_background, "setImageAlpha", playerWidgetBackgroundAlpha(transparency))
            // The smallest size has no background: its square cover is the widget.
            val rim = if (tiny) 0 else playerWidgetRimAlpha(transparency)
            views.setViewVisibility(R.id.player_widget_rim, if (rim > 0) View.VISIBLE else View.GONE)
            views.setInt(R.id.player_widget_rim, "setColorFilter", colors.onContainer)
            views.setInt(R.id.player_widget_rim, "setImageAlpha", rim)
            val artist = showArtist && playerWidgetShowsArtist(size, width, height)
            setText(context, views, state, alone = showArtist && !artist)
            if (!tiny) views.setViewVisibility(R.id.player_widget_artist, if (artist) View.VISIBLE else View.GONE)
            // Over a full-bleed cover the text sits on a dark scrim.
            val overCover = compact && cover != null
            views.setTextColor(R.id.player_widget_title, if (overCover) Color.WHITE else colors.onContainer)
            views.setTextColor(R.id.player_widget_artist, if (overCover) 0xd9ffffff.toInt() else colors.onContainerVariant)
            val artBitmap = when {
                tiny -> squareCover(cover, width, height, density, corner, colors)
                // The cover layout stacks a line or two and the controls over the picture.
                size == PlayerWidgetSize.COVER ->
                    filledCover(context, cover, width, height, density, corner, colors, if (showArtist) 110 else 92)
                compact -> filledCover(context, cover, width, height, density, corner, colors, 0, classicCompact)
                // A strip shows it 64 dp wide, the others as large as Dart writes it.
                cover != null -> roundedCover(cover, if (size in stripSizes) (64 * density).toInt() else 512)
                else -> placeholder(context, colors)
            }
            ownedBitmaps?.add(artBitmap)
            views.setImageViewBitmap(R.id.player_widget_art, artBitmap)

            fun bind(root: Int, shape: Int?, icon: Int, iconRes: Int, fill: Int, tint: Int, command: String) {
                val enabled = active && when (command) {
                    "previous" -> state.optBoolean("canPrevious")
                    "next" -> state.optBoolean("canNext")
                    "shuffle", "repeat", "favorite" -> state.optBoolean("song")
                    else -> true
                }
                if (shape != null) views.setInt(shape, "setColorFilter", fill)
                views.setImageViewResource(icon, iconRes)
                views.setInt(icon, "setColorFilter", tint)
                // A widget may set a view's alpha only from Android 12; before
                // it the call fails the whole widget, so the two images of
                // the button dim instead.
                if (Build.VERSION.SDK_INT >= 31) {
                    views.setFloat(root, "setAlpha", if (enabled) 1f else DISABLED_ALPHA)
                } else {
                    val alpha = if (enabled) 255 else (DISABLED_ALPHA * 255).toInt()
                    if (shape != null) views.setInt(shape, "setImageAlpha", alpha)
                    views.setInt(icon, "setImageAlpha", alpha)
                }
                views.setBoolean(root, "setEnabled", enabled)
                views.setOnClickPendingIntent(root, commandIntent(context, command))
            }
            views.setImageViewResource(R.id.player_widget_play_shape, if (playing) R.drawable.widget_shape_squircle else R.drawable.widget_shape_pill)
            if (tiny) {
                // A see-through button, so the cover stays the widget.
                bind(R.id.player_widget_play, R.id.player_widget_play_shape, R.id.player_widget_play_icon,
                    if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play, Color.BLACK, Color.WHITE, "toggle")
                views.setInt(R.id.player_widget_play_shape, "setImageAlpha", 115)
            } else {
                bind(R.id.player_widget_play, R.id.player_widget_play_shape, R.id.player_widget_play_icon,
                    if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play, colors.primary, colors.onPrimary, "toggle")
            }
            if (classicRow) {
                fitClassicRow(views, width, height, density)
            } else if (classicCompact) {
                fitClassicCompact(views, width, height, density)
            }
            if (classicRow || !classicCompact && size != PlayerWidgetSize.MINI && !tiny) {
                bind(R.id.player_widget_previous, R.id.player_widget_previous_shape, R.id.player_widget_previous_icon,
                    R.drawable.ic_widget_previous, colors.tonal, colors.onTonal, "previous")
                bind(R.id.player_widget_next, R.id.player_widget_next_shape, R.id.player_widget_next_icon,
                    R.drawable.ic_widget_next, colors.tonal, colors.onTonal, "next")
            }
            if (size == PlayerWidgetSize.STRIP_LOW && width < 250) {
                // The title needs the cover's room.
                views.setViewVisibility(R.id.player_widget_art, View.GONE)
            }
            if (size in progressSizes) {
                if (Build.VERSION.SDK_INT >= 31) {
                    views.setColorStateList(R.id.player_widget_progress, "setProgressTintList", ColorStateList.valueOf(colors.primary))
                    views.setColorStateList(R.id.player_widget_progress, "setProgressBackgroundTintList",
                        ColorStateList.valueOf(ColorUtils.setAlphaComponent(colors.onContainer, 0x38)))
                }
                if (size in timedSizes) {
                    views.setTextColor(R.id.player_widget_elapsed, colors.onContainerVariant)
                    views.setTextColor(R.id.player_widget_duration, colors.onContainerVariant)
                }
                setProgress(views, state, size, height, System.currentTimeMillis())
            }
            if (size == PlayerWidgetSize.IMMERSIVE) renderExtras(context, views, state, colors, ::bind)
            views.setContentDescription(R.id.player_widget_play, context.getString(if (playing) R.string.player_widget_pause else R.string.player_widget_play))
            views.setOnClickPendingIntent(R.id.player_widget_root, launchIntent(context, "open"))
            return views
        }

        /**
         * The largest size adds shuffle, repeat, the Loved star, the file's
         * quality and the next song. [bind] wires a button as render does.
         */
        private fun renderExtras(
            context: Context, views: RemoteViews, state: JSONObject, colors: Palette,
            bind: (root: Int, shape: Int?, icon: Int, iconRes: Int, fill: Int, tint: Int, command: String) -> Unit,
        ) {
            val active = state.optBoolean("canPlay")
            val shuffle = state.optBoolean("shuffle")
            bind(R.id.player_widget_shuffle, R.id.player_widget_shuffle_shape, R.id.player_widget_shuffle_icon,
                if (shuffle) R.drawable.ic_notification_shuffle_on else R.drawable.ic_notification_shuffle,
                colors.tonal, if (shuffle) colors.onTonal else colors.onContainerVariant, "shuffle")
            views.setViewVisibility(R.id.player_widget_shuffle_shape, if (shuffle) View.VISIBLE else View.INVISIBLE)
            views.setContentDescription(R.id.player_widget_shuffle,
                context.getString(if (shuffle) R.string.player_widget_shuffle_on else R.string.player_widget_shuffle_off))

            val repeat = state.optString("repeat")
            val repeating = repeat == "all" || repeat == "one"
            bind(R.id.player_widget_repeat, R.id.player_widget_repeat_shape, R.id.player_widget_repeat_icon,
                if (repeat == "one") R.drawable.ic_widget_repeat_one else R.drawable.ic_widget_repeat,
                colors.tonal, if (repeating) colors.onTonal else colors.onContainerVariant, "repeat")
            views.setViewVisibility(R.id.player_widget_repeat_shape, if (repeating) View.VISIBLE else View.INVISIBLE)
            views.setContentDescription(R.id.player_widget_repeat, context.getString(when (repeat) {
                "all" -> R.string.player_widget_repeat_all
                "one" -> R.string.player_widget_repeat_one
                else -> R.string.player_widget_repeat_off
            }))

            val loved = state.optBoolean("loved")
            bind(R.id.player_widget_favorite, null, R.id.player_widget_favorite_icon,
                if (loved) R.drawable.ic_notification_star_filled else R.drawable.ic_notification_star,
                0, if (loved) colors.primary else colors.onContainerVariant, "favorite")
            views.setViewVisibility(R.id.player_widget_favorite, if (state.optBoolean("song")) View.VISIBLE else View.GONE)
            views.setContentDescription(R.id.player_widget_favorite,
                context.getString(if (loved) R.string.player_widget_unfavorite else R.string.player_widget_favorite))

            val quality = state.optString("quality")
            views.setViewVisibility(R.id.player_widget_quality, if (active && quality.isNotEmpty()) View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.player_widget_quality_text, quality)
            views.setInt(R.id.player_widget_quality_shape, "setColorFilter", colors.tonal)
            views.setTextColor(R.id.player_widget_quality_text, colors.onTonal)

            val next = listOf(state.optString("nextTitle"), state.optString("nextArtist"))
                .filter { it.isNotEmpty() }.joinToString(" · ")
            views.setViewVisibility(R.id.player_widget_up_next, if (active && next.isNotEmpty()) View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.player_widget_up_next, context.getString(R.string.player_widget_up_next, next))
            views.setTextColor(R.id.player_widget_up_next, colors.onContainerVariant)
        }

        /**
         * The classic filled cover below the size it was made for: a narrow
         * one drops the text for a centred play button, a short one padding.
         */
        private fun fitClassicCompact(views: RemoteViews, width: Int, height: Int, density: Float) {
            if (width < PLAYER_WIDGET_CLASSIC_MIN) views.setViewVisibility(R.id.player_widget_classic_text, View.GONE)
            val padding = playerWidgetClassicPadding(width, height)
            if (padding < 12) {
                val px = (padding * density).toInt()
                views.setViewPadding(R.id.player_widget_classic_row, px, px, px, px)
            }
            // A widget may resize a view only from Android 12.
            val side = minOf(width, height)
            if (side < 52 && Build.VERSION.SDK_INT >= 31) {
                views.setViewLayoutWidth(R.id.player_widget_play, side.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.player_widget_play, side.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
            }
        }

        /** The classic filled cover as a single row, with previous and next around play. */
        private fun fitClassicRow(views: RemoteViews, width: Int, height: Int, density: Float) {
            fun px(dp: Int) = (dp * density).toInt()
            // A widget may resize a view only from Android 12.
            val resizes = Build.VERSION.SDK_INT >= 31
            val play = if (resizes) minOf(52, height - 12) else 52
            val padding = playerWidgetClassicPadding(width, height, play)
            // Low rows have round ends, which the words stay clear of.
            val side = maxOf(padding, 8)
            val skip = minOf(40, height - 14)
            views.setViewPadding(R.id.player_widget_classic_row, px(side), px(padding), px(side), px(padding))
            if (height < 80) views.setViewPadding(R.id.player_widget_classic_text, px(4), 0, px(4), 0)
            for ((id, dp) in listOf(
                R.id.player_widget_previous to skip, R.id.player_widget_play to play, R.id.player_widget_next to skip,
            )) {
                views.setViewVisibility(id, View.VISIBLE)
                if (!resizes) continue
                views.setViewLayoutWidth(id, dp.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(id, dp.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
            }
        }

        fun seed(state: JSONObject) = state.optLong("background", 0xff292433).toInt()

        class Palette(
            val container: Int,
            val onContainer: Int,
            val onContainerVariant: Int,
            val primary: Int,
            val onPrimary: Int,
            val tonal: Int,
            val onTonal: Int,
        )

        /**
         * Light and Dark follow the wallpaper's dynamic colours where the
         * system provides them. Artwork derives tonal roles from the cover.
         */
        fun palette(context: Context, theme: String?, seed: Int): Palette {
            if (theme != "light" && theme != "dark") return tonalPalette(seed, dark = true)
            val dark = theme == "dark"
            if (Build.VERSION.SDK_INT < 31) return tonalPalette(0xff6750a4.toInt(), dark)
            fun c(id: Int) = context.getColor(id)
            return if (dark) Palette(
                c(android.R.color.system_neutral1_900), c(android.R.color.system_neutral1_50),
                c(android.R.color.system_neutral2_200), c(android.R.color.system_accent1_200),
                c(android.R.color.system_accent1_800), c(android.R.color.system_accent2_700),
                c(android.R.color.system_accent2_100),
            ) else Palette(
                c(android.R.color.system_neutral1_50), c(android.R.color.system_neutral1_900),
                c(android.R.color.system_neutral2_700), c(android.R.color.system_accent1_600),
                c(android.R.color.system_accent1_0), c(android.R.color.system_accent2_100),
                c(android.R.color.system_accent2_900),
            )
        }

        private fun tonalPalette(seed: Int, dark: Boolean): Palette {
            val hsl = FloatArray(3)
            ColorUtils.colorToHSL(seed, hsl)
            val s = hsl[1]
            fun tone(saturation: Float, lightness: Float) =
                ColorUtils.HSLToColor(floatArrayOf(hsl[0], saturation.coerceIn(0f, 1f), lightness))
            return if (dark) Palette(
                container = tone(minOf(s, 0.42f), 0.15f),
                onContainer = tone(minOf(s, 0.12f), 0.95f),
                onContainerVariant = tone(minOf(s, 0.18f), 0.76f),
                primary = tone(s.coerceIn(0.35f, 0.75f), 0.80f),
                onPrimary = tone(minOf(s, 0.5f), 0.16f),
                tonal = tone(minOf(s, 0.38f), 0.26f),
                onTonal = tone(minOf(s, 0.3f), 0.90f),
            ) else Palette(
                container = tone(minOf(s, 0.4f), 0.96f),
                onContainer = tone(minOf(s, 0.2f), 0.11f),
                onContainerVariant = tone(minOf(s, 0.15f), 0.32f),
                primary = tone(s.coerceIn(0.3f, 0.6f), 0.42f),
                onPrimary = Color.WHITE,
                tonal = tone(minOf(s, 0.45f), 0.88f),
                onTonal = tone(minOf(s, 0.4f), 0.14f),
            )
        }

        /** [source] as a square with round corners, [most] pixels wide at most. */
        private fun roundedCover(source: Bitmap, most: Int): Bitmap {
            val shorter = minOf(source.width, source.height)
            val size = minOf(shorter, most).coerceAtLeast(1)
            // Halved first where it shrinks a lot, or fine details turn rough.
            val scaled = if (shorter >= size * 2) {
                Bitmap.createScaledBitmap(source, source.width / 2, source.height / 2, true)
            } else {
                source
            }
            val result = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            // Expressive covers use large corners: about a fifth of the side.
            val radius = size * 0.2f
            val area = RectF(0f, 0f, size.toFloat(), size.toFloat())
            Canvas(result).drawRoundRect(area, radius, radius, OutsideArt.picture(scaled, area))
            if (scaled !== source) scaled.recycle()
            return result
        }

        /**
         * The smallest size's square, as wide as the shorter side. A taller
         * or wider cell centres it instead of stretching the cover.
         */
        private fun squareCover(
            source: Bitmap?, width: Int, height: Int, density: Float, corner: Float, colors: Palette,
        ): Bitmap {
            val side = minOf(width, height).coerceAtLeast(1)
            val scale = minOf(density, 2f, 384f / side)
            val px = (side * scale).toInt().coerceAtLeast(1)
            val result = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            val radius = minOf(corner * scale / density, px * 0.24f)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            if (source == null) {
                paint.color = colors.tonal
            } else {
                val crop = minOf(source.width, source.height).toFloat()
                paint.shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                    setLocalMatrix(android.graphics.Matrix().apply {
                        setScale(px / crop, px / crop)
                        preTranslate(-(source.width - crop) / 2, -(source.height - crop) / 2)
                    })
                }
            }
            Canvas(result).drawRoundRect(0f, 0f, px.toFloat(), px.toFloat(), radius, radius, paint)
            return result
        }

        /**
         * The compact widget's cover fills it edge to edge under a bottom
         * scrim. [content] is the height in dp of what sits over the picture,
         * or 0 for the single line of the smallest size. The [classic] look
         * keeps its old picture down to [PLAYER_WIDGET_CLASSIC_MIN].
         */
        private fun filledCover(
            context: Context, source: Bitmap?, width: Int, height: Int,
            density: Float, corner: Float, colors: Palette, content: Int,
            classic: Boolean = false,
        ): Bitmap {
            val scale = minOf(density, 2f, 512f / maxOf(width, height, 1))
            val w = (width * scale).toInt().coerceAtLeast(1)
            val h = (height * scale).toInt().coerceAtLeast(1)
            val result = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(result)
            val radius = corner * scale / density
            // Where the text and controls begin, in the picture's own pixels.
            val contentTop = if (content > 0) (h - content * scale).coerceAtLeast(0f) else h * 0.7f
            // A single row is shorter than it is wide: its line and play
            // button fill it, with no room for the note above them.
            val row = content == 0 && if (classic) height < PLAYER_WIDGET_CLASSIC_MIN else w > h
            if (source == null) {
                // A narrow classic cover has its play button where the note would be.
                if (row || (classic && width < PLAYER_WIDGET_CLASSIC_MIN)) return result
                val icon = context.getDrawable(R.drawable.ic_widget_music)!!.mutate()
                icon.setTint(colors.onContainerVariant)
                val side = if (content > 0) minOf(w * 0.34f, contentTop * 0.6f) else minOf(w, h) * 0.34f
                val left = (w - side) / 2
                val top = if (content > 0) (contentTop - side) / 2 else (h - side) / 2 - h * 0.12f
                icon.setBounds(left.toInt(), top.toInt(), (left + side).toInt(), (top + side).toInt())
                icon.draw(canvas)
                return result
            }
            val crop = minOf(source.width / w.toFloat(), source.height / h.toFloat())
            val sw = w * crop
            val sh = h * crop
            val matrix = android.graphics.Matrix().apply {
                setScale(1 / crop, 1 / crop)
                preTranslate(-(source.width - sw) / 2, -(source.height - sh) / 2)
            }
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(matrix) }
            }
            canvas.drawRoundRect(0f, 0f, w.toFloat(), h.toFloat(), radius, radius, paint)
            canvas.drawRoundRect(0f, 0f, w.toFloat(), h.toFloat(), radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                // A taller stack starts its scrim above the first line, so the
                // title is as legible as the single line of the smallest size.
                // A row's line sits mid-height, so its scrim starts above the top.
                val from = when {
                    content > 0 -> (contentTop - h * 0.3f).coerceAtLeast(0f)
                    row -> -h * 0.5f
                    else -> h * 0.35f
                }
                val to = if (content > 0) contentTop + (h - contentTop) * 0.5f else h.toFloat()
                shader = LinearGradient(0f, from, 0f, to, Color.TRANSPARENT, 0xcc000000.toInt(), Shader.TileMode.CLAMP)
            })
            return result
        }

        private fun placeholder(context: Context, colors: Palette): Bitmap {
            val size = 384
            val result = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(result)
            val radius = size * 0.2f
            canvas.drawRoundRect(0f, 0f, size.toFloat(), size.toFloat(), radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colors.tonal })
            val icon = context.getDrawable(R.drawable.ic_widget_music)!!.mutate()
            icon.setTint(colors.onTonal)
            icon.setBounds(132, 132, 252, 252)
            icon.draw(canvas)
            return result
        }
    }
}

/**
 * Moves the progress lines once a second while a song plays. The loop ends
 * when playback stops or no widget shows a progress line, and rests while the
 * screen is off.
 */
internal object PlayerWidgetProgress {
    private val main = Handler(Looper.getMainLooper())
    private val scheduled = AtomicBoolean(false)
    private val waiting = AtomicBoolean(false)
    @Volatile private var app: Context? = null

    private val tick = Runnable {
        scheduled.set(false)
        PlayerWidgetProvider.widgetExecutor.execute { step() }
    }

    fun sync(context: Context, state: JSONObject) {
        app = context.applicationContext
        if (moving(state) && scheduled.compareAndSet(false, true)) main.postDelayed(tick, 1000)
    }

    private fun moving(state: JSONObject) = PlayerWidgetBridge.live && state.optBoolean("playing") &&
        state.optDouble("speed", 0.0) > 0 && state.optLong("duration") > 0

    private fun step() {
        val context = app ?: return
        val state = PlayerWidgetBridge.latestState(context)
        if (!moving(state)) return
        if (context.getSystemService(PowerManager::class.java)?.isInteractive == false) {
            waitForScreen(context)
        } else if (PlayerWidgetProvider.updateProgress(context, state)) {
            sync(context, state)
        }
    }

    private fun waitForScreen(context: Context) {
        if (!waiting.compareAndSet(false, true)) return
        context.registerReceiver(object : BroadcastReceiver() {
            override fun onReceive(received: Context, intent: Intent) {
                context.unregisterReceiver(this)
                waiting.set(false)
                PlayerWidgetProvider.widgetExecutor.execute { step() }
            }
        }, IntentFilter(Intent.ACTION_SCREEN_ON))
        // The screen may have come on in between.
        if (context.getSystemService(PowerManager::class.java)?.isInteractive != false) {
            PlayerWidgetBridge.latestState(context).let { sync(context, it) }
        }
    }
}

object PlayerWidgetBridge : FlutterEngine.EngineLifecycleListener {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    @Volatile private var ready = false

    /** Whether the app is running to play: only then does a song move on. */
    val live: Boolean get() = ready && channel != null

    /** The state Dart last sent, read on the widget thread. */
    fun latestState(context: Context): JSONObject = cachedState ?: PlayerWidgetProvider.state(context)
    private var pendingCommand: String? = null
    private val worker = PlayerWidgetProvider.widgetExecutor
    private val main = Handler(Looper.getMainLooper())
    private var cachedState: JSONObject? = null
    private var cachedPersisted: String? = null

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        if (engine !== flutterEngine) {
            engine?.removeEngineLifecycleListener(this)
            engine = flutterEngine
            flutterEngine.addEngineLifecycleListener(this)
            ready = false
        }
        val app = context.applicationContext
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.zarz.mornye/player_widget").also { bridge ->
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ready" -> {
                        ready = true
                        result.success(null)
                        pendingCommand?.let { command(it) {} }
                        pendingCommand = null
                    }
                    "getInstalledWidgetCount" -> {
                        worker.execute {
                            try {
                                val count = PlayerWidgetProvider.installedCount(app)
                                main.post { result.success(count) }
                            } catch (error: Exception) {
                                main.post { result.error("widget_count_failed", error.message, null) }
                            }
                        }
                    }
                    "update" -> {
                        val data = call.arguments as? Map<*, *>
                        if (data == null) { result.error("bad_state", "Missing widget state", null); return@setMethodCallHandler }
                        worker.execute {
                            try {
                                val installed = PlayerWidgetProvider.installedCount(app)
                                val bytes = data["artwork"] as? ByteArray
                                val state = JSONObject()
                                data.forEach { (key, value) ->
                                    if (key is String && key != "artwork") state.put(key, JSONObject.wrap(value))
                                }
                                val isLyric = state.optBoolean("lyric")
                                // Transient lyric ticks with no widget installed need no disk or IPC work.
                                if (installed == 0 && isLyric && bytes == null) {
                                    main.post { result.success(null) }
                                    return@execute
                                }
                                val prefs = PlayerWidgetProvider.preferences(app)
                                val old = cachedState ?: JSONObject(prefs.getString("state", "{}")!!)
                                val cover = File(app.filesDir, "player-widget-cover.png")
                                if (installed > 0 && bytes != null &&
                                    (old.optString("artworkKey") != data["artworkKey"] || !cover.isFile)) {
                                    val temp = File(app.filesDir, "player-widget-cover.tmp")
                                    temp.writeBytes(bytes)
                                    check(temp.renameTo(cover))
                                }
                                val light = bytes == null && onlyChanged(old, state, lightKeys)
                                val textOnly = light && onlyChanged(old, state, textKeys)
                                cachedState = state
                                // A lyric line alone is not stored. Anything else is, since a
                                // resized or newly added widget draws from the stored state.
                                if (!isLyric || !textOnly) {
                                    val serialized = state.toString()
                                    if (serialized != cachedPersisted) {
                                        prefs.edit().putString("state", serialized).apply()
                                        cachedPersisted = serialized
                                    }
                                }
                                if (installed > 0) {
                                    if (light) {
                                        PlayerWidgetProvider.updateLight(app, state)
                                    } else {
                                        PlayerWidgetProvider.update(app, stateOverride = state)
                                    }
                                }
                                main.post { result.success(null) }
                            } catch (error: Exception) {
                                main.post { result.error("widget_update", error.message, null) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** What a lyric line changes. */
    private val textKeys = setOf("title", "artist", "lyric")

    /** A seek or a new tempo also moves the progress line, still without the cover. */
    private val lightKeys = textKeys + setOf("position", "positionAt", "speed")

    private fun onlyChanged(old: JSONObject, new: JSONObject, keys: Set<String>): Boolean {
        if (old.length() == 0) return false
        val checked = HashSet<String>()
        for (key in new.keys()) {
            if (key in keys) continue
            checked.add(key)
            // Numbers come back from the stored text in another width.
            if (old.opt(key)?.toString() != new.opt(key)?.toString()) return false
        }
        for (key in old.keys()) {
            if (key in keys || checked.contains(key)) continue
            if (old.opt(key)?.toString() != new.opt(key)?.toString()) return false
        }
        return true
    }

    override fun onPreEngineRestart() {
        ready = false
    }

    fun installedWidgetsChanged(context: Context, count: Int = PlayerWidgetProvider.installedCount(context)) {
        main.post {
            if (ready) channel?.invokeMethod("installedWidgetCountChanged", count)
        }
    }

    override fun onEngineWillDestroy() {
        ready = false
        channel = null
        pendingCommand = null
        engine = null
    }

    fun handleIntent(intent: Intent?) {
        val action = intent?.getStringExtra(PlayerWidgetProvider.COMMAND) ?: return
        intent.removeExtra(PlayerWidgetProvider.COMMAND)
        if (!command(action) {}) pendingCommand = action
    }

    fun command(action: String, completion: () -> Unit): Boolean {
        val bridge = channel ?: return false
        if (!ready) return false
        var finished = false
        fun finish() { if (!finished) { finished = true; completion() } }
        main.postDelayed({ finish() }, 8500)
        bridge.invokeMethod("command", action, object : MethodChannel.Result {
            override fun success(result: Any?) = finish()
            override fun error(code: String, message: String?, details: Any?) = finish()
            override fun notImplemented() = finish()
        })
        return true
    }
}
