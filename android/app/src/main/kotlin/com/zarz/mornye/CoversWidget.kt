package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.util.DisplayMetrics
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** What the app's drawn widgets have in common: one picture under real words and buttons. */
internal object DrawnWidget {
    /** The corner the system gives a widget, in dp. */
    fun corner(context: Context): Float = if (Build.VERSION.SDK_INT >= 31) {
        context.resources.getDimension(android.R.dimen.system_app_widget_background_radius) /
            context.resources.displayMetrics.density
    } else {
        28f
    }

    /** The corner of what fills a widget: from Android 12 the layout cuts it. */
    fun cut(context: Context): Float = if (Build.VERSION.SDK_INT >= 31) 0f else corner(context)

    /**
     * Draws [stage] and shows it at its own size, at the bottom of the widget
     * when [low], else in the middle. Some launchers give a widget more or less
     * room than they say, which would stretch the picture away from the words.
     */
    fun stage(context: Context, views: RemoteViews, stage: Box, low: Boolean = false, draw: (Canvas) -> Unit): Bitmap {
        val picture = OutsideArt.sheet(context, stage.width, stage.height) { canvas ->
            canvas.translate(-stage.left, -stage.top)
            draw(canvas)
        }
        // Its size in dp is what the stage wraps before Android 12.
        picture.density = (picture.width * DisplayMetrics.DENSITY_DEFAULT / stage.width).roundToInt()
        views.setImageViewBitmap(R.id.player_widget_art, picture)
        val gravity = if (low) Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL else Gravity.CENTER
        views.setInt(R.id.player_widget_stage_box, "setGravity", gravity)
        if (Build.VERSION.SDK_INT >= 31) {
            views.setViewLayoutWidth(R.id.player_widget_stage, stage.width, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.player_widget_stage, stage.height, TypedValue.COMPLEX_UNIT_DIP)
        }
        return picture
    }

    /** Places the only child of [id] in [box] on the [stage]; a widget cannot move a view, but can pad its parent. */
    fun place(context: Context, views: RemoteViews, id: Int, box: Box, stage: Box) {
        val density = context.resources.displayMetrics.density
        fun px(dp: Float) = max(0, (dp * density).toInt())
        views.setViewVisibility(id, View.VISIBLE)
        views.setViewPadding(
            id, px(box.left - stage.left), px(box.top - stage.top), px(stage.right - box.right), px(stage.bottom - box.bottom),
        )
    }

    /** Shows [picture] behind the stage over all of the widget, or hides [id] without one. */
    fun fill(views: RemoteViews, id: Int, picture: Bitmap?) {
        views.setViewVisibility(id, if (picture == null) View.GONE else View.VISIBLE)
        picture?.let { views.setImageViewBitmap(id, it) }
    }

    /** How far a run or a song is, as the colour that fills [width] by [height]. */
    fun pour(context: Context, width: Float, height: Float, part: Float, wave: Float, color: Int): Bitmap =
        OutsideArt.sheet(context, width, height, maxScale = 2f) { canvas ->
            val area = RectF(0f, 0f, width, height)
            canvas.clipPath(OutsideArt.card(area, cut(context)))
            canvas.drawPath(OutsideArt.pour(area, part, wave), OutsideArt.fill(color))
        }

    /** Large system fonts grow the words only as far as the drawn picture leaves room. */
    fun textSize(context: Context, views: RemoteViews, id: Int, size: Float) =
        views.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, scaled(context, size))

    /** [size] in dp with the system's font size in it. */
    fun scaled(context: Context, size: Float): Float =
        size * context.resources.configuration.fontScale.coerceIn(0.85f, 1.15f)

    /** The [card] itself, which alone lets the wallpaper through, and its edge in the colour [on] it. */
    fun background(views: RemoteViews, card: Int, on: Int, transparency: Int) {
        views.setInt(R.id.player_widget_background, "setColorFilter", card)
        views.setInt(R.id.player_widget_background, "setImageAlpha", playerWidgetBackgroundAlpha(transparency))
        val rim = playerWidgetRimAlpha(transparency)
        views.setViewVisibility(R.id.player_widget_rim, if (rim > 0) View.VISIBLE else View.GONE)
        views.setInt(R.id.player_widget_rim, "setColorFilter", on)
        views.setInt(R.id.player_widget_rim, "setImageAlpha", rim)
    }

    /** The chosen colours: the cover's, the wallpaper's, or the wallpaper's by day and night. */
    fun tones(context: Context, theme: String?, seed: Int): Tones = when (theme) {
        "light" -> system(context, seed, dark = false)
        "dark" -> system(context, seed, dark = true)
        "system" -> system(context, seed, OutsideArt.isDark(context))
        else -> OutsideArt.tones(seed, dark = true)
    }

    private fun system(context: Context, seed: Int, dark: Boolean): Tones {
        if (Build.VERSION.SDK_INT < 31) return OutsideArt.tones(OutsideArt.BRAND, dark)
        val colors = PlayerWidgetProvider.palette(context, if (dark) "dark" else "light", seed)
        fun c(id: Int) = context.getColor(id)
        return Tones(
            card = if (dark) colors.container else c(android.R.color.system_accent2_50),
            on = colors.onContainer,
            soft = colors.onContainerVariant,
            accent = colors.primary,
            onAccent = colors.onPrimary,
            tonal = if (dark) c(android.R.color.system_accent1_700) else c(android.R.color.system_accent1_200),
            onTonal = if (dark) c(android.R.color.system_accent1_100) else c(android.R.color.system_accent1_900),
            raised = if (dark) c(android.R.color.system_accent1_600) else c(android.R.color.system_accent1_300),
        )
    }

    /** The round button: soft like the covers, or a plain circle beside plain covers. */
    fun button(
        context: Context, canvas: Canvas, icon: Int, box: Box, shape: CoverShape, soft: SoftShape, tones: Tones, size: Float,
    ) {
        val radius = box.width / 2
        val outline = if (shape == CoverShape.SHAPES) soft else SoftShape.CIRCLE
        canvas.drawPath(outline.path(box.x, box.y, radius), OutsideArt.fill(tones.accent))
        OutsideArt.icon(context, canvas, icon, box.x, box.y, size, tones.onAccent)
    }
}

/** The player widget's Covers layout. */
internal object CoversWidget {
    private const val DISABLED = 97
    private val boxes = mapOf(
        "toggle" to (R.id.player_widget_play_box to R.id.player_widget_play),
        "previous" to (R.id.player_widget_previous_box to R.id.player_widget_previous),
        "next" to (R.id.player_widget_next_box to R.id.player_widget_next),
        "shuffle" to (R.id.player_widget_shuffle_box to R.id.player_widget_shuffle),
        "favorite" to (R.id.player_widget_favorite_box to R.id.player_widget_favorite),
    )

    /** The colour of the cover on disk, so that a moving line need not read it again. */
    @Volatile private var known: Pair<String, Int>? = null

    private class Song(val title: String, val artist: String, val cover: String)

    private fun next(state: JSONObject): List<Song> {
        val list = state.optJSONArray("next") ?: return emptyList()
        return (0 until list.length()).mapNotNull { list.optJSONObject(it) }
            .map { Song(it.optString("title"), it.optString("artist"), it.optString("cover")) }
    }

    fun plan(state: JSONObject, style: PlayerWidgetStyle, width: Int, height: Int): CoversPlan {
        val songs = if (style.next && state.optBoolean("canPlay")) next(state).size else 0
        return CoversPlan(width.toFloat(), height.toFloat(), songs, style.artist)
    }

    fun shape(context: Context, style: PlayerWidgetStyle): CoverShape =
        CoverShape.parse(style.shape) ?: OutsideLook.read(context).shape

    fun seed(state: JSONObject, cover: Bitmap?): Int {
        val key = state.optString("artworkKey")
        if (key.isEmpty()) return OutsideArt.BRAND
        known?.let { if (it.first == key) return it.second }
        return cover?.let(OutsideArt::seed)?.also { known = key to it } ?: PlayerWidgetProvider.seed(state)
    }

    /** [loaded] runs when a cover of the next songs, which this lacks, is there. */
    fun render(
        context: Context, state: JSONObject, cover: Bitmap?, style: PlayerWidgetStyle, width: Int, height: Int,
        owned: MutableList<Bitmap>?, loaded: (() -> Unit)?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_covers)
        val plan = plan(state, style, width, height)
        val shape = shape(context, style)
        val seed = seed(state, cover)
        val tones = DrawnWidget.tones(context, style.theme, seed)
        val songs = next(state)
        val covers = songs.take(max(plan.pieces, plan.rows)).map {
            OutsideCovers.stored(context, it.cover) ?: OutsideCovers.get(context, it.cover, loaded)
        }
        // Where the cover fills the widget, there is no card to see through.
        val whole = plan.filled && plan.form != CoversPlan.Form.TALL
        DrawnWidget.background(views, tones.card, tones.on, if (whole) 0 else style.transparency)

        val now = CoverArt(cover, seed)
        val behind = if (plan.filled) {
            OutsideArt.sheet(context, plan.picture.width, plan.picture.height) { canvas ->
                drawBehind(context, canvas, plan, now, tones)
            }
        } else {
            null
        }
        behind?.let { owned?.add(it) }
        DrawnWidget.fill(views, R.id.player_widget_cover, behind)
        val all = Box(0f, 0f, plan.width, plan.height)
        DrawnWidget.place(context, views, R.id.player_widget_fill_box, if (plan.filled) plan.picture else all, all)
        val low = plan.form == CoversPlan.Form.SQUARE || plan.form == CoversPlan.Form.TALL
        val picture = DrawnWidget.stage(context, views, plan.stage, low) { canvas ->
            draw(context, canvas, plan, state, now, covers, shape, tones)
        }
        owned?.add(picture)

        PlayerWidgetProvider.setText(context, views, state, alone = style.artist && !plan.artist)
        views.setViewVisibility(
            R.id.player_widget_text, if (plan.form == CoversPlan.Form.CELL) View.GONE else View.VISIBLE,
        )
        if (plan.form != CoversPlan.Form.CELL) {
            DrawnWidget.place(context, views, R.id.player_widget_text, plan.text, plan.stage)
        }
        views.setTextColor(R.id.player_widget_title, tones.on)
        views.setTextColor(R.id.player_widget_artist, tones.soft)
        views.setViewVisibility(R.id.player_widget_artist, if (plan.artist) View.VISIBLE else View.GONE)
        DrawnWidget.textSize(context, views, R.id.player_widget_title, plan.titleSize)
        DrawnWidget.textSize(context, views, R.id.player_widget_artist, plan.artistSize)

        val places = plan.buttons.toMap() + ("toggle" to plan.play)
        for ((command, ids) in boxes) {
            val (box, button) = ids
            val place = places[command]
            if (place == null) {
                views.setViewVisibility(box, View.GONE)
                continue
            }
            DrawnWidget.place(context, views, box, place, plan.stage)
            views.setBoolean(button, "setEnabled", enabled(state, command))
            views.setOnClickPendingIntent(button, PlayerWidgetProvider.commandIntent(context, command))
        }
        fun describe(id: Int, text: Int) = views.setContentDescription(id, context.getString(text))
        describe(R.id.player_widget_play, if (playing(state)) R.string.player_widget_pause else R.string.player_widget_play)
        describe(
            R.id.player_widget_shuffle,
            if (state.optBoolean("shuffle")) R.string.player_widget_shuffle_on else R.string.player_widget_shuffle_off,
        )
        describe(
            R.id.player_widget_favorite,
            if (state.optBoolean("loved")) R.string.player_widget_unfavorite else R.string.player_widget_favorite,
        )

        views.removeAllViews(R.id.player_widget_rows)
        views.setViewVisibility(R.id.player_widget_rows, if (plan.rows > 0) View.VISIBLE else View.GONE)
        if (plan.rows > 0) {
            DrawnWidget.place(context, views, R.id.player_widget_rows, plan.rowsArea, plan.stage)
            for (index in 0 until plan.rows) {
                views.addView(R.id.player_widget_rows, row(context, songs[index], covers[index], index, shape, tones, owned))
            }
        }
        setProgress(context, views, state, plan, style, tones, System.currentTimeMillis())?.let { owned?.add(it) }
        views.setOnClickPendingIntent(R.id.player_widget_root, PlayerWidgetProvider.launchIntent(context, "open"))
        return views
    }

    /** Only the words and the line, over what [render] set; null when [onlyLine] and nothing moves now. */
    fun light(
        context: Context, state: JSONObject, style: PlayerWidgetStyle, width: Int, height: Int, now: Long, onlyLine: Boolean,
        owned: MutableList<Bitmap>,
    ): RemoteViews? {
        val plan = plan(state, style, width, height)
        if (onlyLine && plan.line == null) return null
        val views = RemoteViews(context.packageName, R.layout.widget_covers)
        if (!onlyLine) PlayerWidgetProvider.setText(context, views, state, alone = style.artist && !plan.artist)
        val tones = DrawnWidget.tones(context, style.theme, seed(state, null))
        setProgress(context, views, state, plan, style, tones, now)?.let(owned::add)
        return views
    }

    fun moves(state: JSONObject, style: PlayerWidgetStyle, width: Int, height: Int): Boolean =
        plan(state, style, width, height).line != null

    private fun playing(state: JSONObject) = PlayerWidgetBridge.live && state.optBoolean("playing")

    private fun enabled(state: JSONObject, command: String) = state.optBoolean("canPlay") && when (command) {
        "previous" -> state.optBoolean("canPrevious")
        "next" -> state.optBoolean("canNext")
        "shuffle", "favorite" -> state.optBoolean("song")
        else -> true
    }

    /** Draws how far the song is and returns the picture of it. */
    private fun setProgress(
        context: Context, views: RemoteViews, state: JSONObject, plan: CoversPlan, style: PlayerWidgetStyle, tones: Tones,
        now: Long,
    ): Bitmap? {
        val line = plan.line
        val duration = state.optLong("duration")
        val fills = plan.form == CoversPlan.Form.ROW
        val timed = duration > 0 && plan.times != null && state.optBoolean("canPlay")
        views.setViewVisibility(R.id.player_widget_progress_row, if (timed) View.VISIBLE else View.GONE)
        val drawn = line != null && state.optBoolean("canPlay") && (!fills || duration > 0)
        if (!drawn || fills) views.setViewVisibility(R.id.player_widget_line_box, View.GONE)
        if (!drawn || !fills) DrawnWidget.fill(views, R.id.player_widget_pour, null)
        if (line == null || !drawn) return null
        val playing = playing(state)
        val position = playerWidgetPosition(
            state.optLong("position"), state.optLong("positionAt"),
            if (playing) state.optDouble("speed", 0.0) else 0.0, duration, now,
        )
        // A station has no length: its whole line waves.
        val part = if (duration > 0) position / duration.toFloat() else 1f
        if (fills) {
            val color = ColorUtils.setAlphaComponent(tones.tonal, playerWidgetBackgroundAlpha(style.transparency))
            val pour = DrawnWidget.pour(context, line.width, line.height, part, if (playing) 5f else 0f, color)
            DrawnWidget.fill(views, R.id.player_widget_pour, pour)
            return pour
        }
        val picture = OutsideArt.sheet(context, line.width, line.height, maxScale = 2f) { canvas ->
            val large = plan.form == CoversPlan.Form.LARGE
            OutsideArt.wave(
                canvas, 0f, line.width, line.height / 2, part, stroke = if (large) 5f else 4f,
                height = if (playing) 2.7f else 0f, length = 19f, color = tones.accent, track = tones.track,
            )
        }
        DrawnWidget.place(context, views, R.id.player_widget_line_box, line, plan.stage)
        views.setImageViewBitmap(R.id.player_widget_line, picture)
        if (timed) {
            DrawnWidget.place(context, views, R.id.player_widget_progress_row, plan.times, plan.stage)
            views.setTextViewText(R.id.player_widget_elapsed, playerWidgetClock(position))
            views.setTextViewText(R.id.player_widget_duration, playerWidgetClock(duration))
            views.setTextColor(R.id.player_widget_elapsed, tones.soft)
            views.setTextColor(R.id.player_widget_duration, tones.soft)
        }
        return picture
    }

    private fun row(
        context: Context, song: Song, cover: CoverArt?, index: Int, shape: CoverShape, tones: Tones, owned: MutableList<Bitmap>?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_covers_row)
        val soft = SoftShape.others[index % SoftShape.others.size]
        val picture = OutsideArt.sheet(context, 40f, 40f) { canvas ->
            OutsideArt.cover(context, canvas, cover, shape.path(soft, 20f, 20f, 20f), 20f, 20f, 20f)
        }
        owned?.add(picture)
        views.setImageViewBitmap(R.id.widget_row_art, picture)
        views.setTextViewText(R.id.widget_row_title, song.title)
        views.setTextViewText(R.id.widget_row_artist, song.artist)
        views.setViewVisibility(R.id.widget_row_artist, if (song.artist.isEmpty()) View.GONE else View.VISIBLE)
        views.setTextColor(R.id.widget_row_title, tones.on)
        views.setTextColor(R.id.widget_row_artist, tones.soft)
        return views
    }

    /** The cover where it fills the widget or its width, darker under the words. */
    private fun drawBehind(context: Context, canvas: Canvas, plan: CoversPlan, now: CoverArt, tones: Tones) {
        val area = RectF(0f, 0f, plan.picture.width, plan.picture.height)
        val outline = OutsideArt.card(area, DrawnWidget.cut(context))
        val bottom = area.bottom
        val note = plan.form == CoversPlan.Form.SQUARE || plan.form == CoversPlan.Form.TALL
        fill(context, canvas, now, outline, area, tones, note)
        when (plan.form) {
            CoversPlan.Form.HALF ->
                shade(canvas, outline, tones.card, floatArrayOf(0f, bottom), intArrayOf(0x80, 0xe6), floatArrayOf(0f, 1f))
            CoversPlan.Form.SQUARE -> shade(
                canvas, outline, tones.card, floatArrayOf(bottom * 0.36f, bottom),
                intArrayOf(0, 0xd8, 0xff), floatArrayOf(0f, 0.52f, 1f),
            )
            else -> Unit
        }
    }

    private fun draw(
        context: Context, canvas: Canvas, plan: CoversPlan, state: JSONObject, now: CoverArt, next: List<CoverArt?>,
        shape: CoverShape, tones: Tones,
    ) {
        val playing = playing(state)
        fun put(cover: CoverArt?, soft: SoftShape, x: Float, y: Float, radius: Float) =
            OutsideArt.cover(context, canvas, cover, shape.path(soft, x, y, radius), x, y, radius)
        // At rest the cover is a square, and playing makes it a cookie.
        val soft = if (playing) SoftShape.COOKIE9 else SoftShape.SQUARE
        val box = plan.picture
        when (plan.form) {
            CoversPlan.Form.CELL, CoversPlan.Form.HALF, CoversPlan.Form.SQUARE, CoversPlan.Form.TALL -> Unit
            CoversPlan.Form.ROW -> put(now, soft, box.x, box.y, box.width / 2)
            CoversPlan.Form.WIDE -> {
                val side = box.width
                put(now, soft, side * 0.455f, box.y + if (plan.pieces > 0) side * 0.02f else 0f, side * 0.385f)
                if (plan.pieces > 0) put(next[0], SoftShape.CLOVER, side * 0.93f, box.top + side * 0.235f, side * 0.135f)
                if (plan.pieces > 1) put(next[1], SoftShape.COOKIE4, side * 0.94f, box.top + side * 0.72f, side * 0.115f)
            }
            CoversPlan.Form.LARGE -> {
                val large = min(box.width * 0.44f, plan.height * 0.36f)
                val x = box.width * 0.49f
                val y = box.y
                val small = min(box.width * 0.13f, max(20f, (y - large) * 0.62f))
                put(now, soft, x, y, large)
                if (plan.pieces > 0) put(next[0], SoftShape.CLOVER, x + large * 0.80f, y - large * 0.98f, small)
                if (plan.pieces > 1) put(next[1], SoftShape.COOKIE4, x + large * 0.62f, y + large * 1.12f, small * 0.86f)
                if (plan.pieces > 2) put(next[2], SoftShape.COOKIE6, x - large * 0.78f, y - large * 1.05f, small * 0.7f)
                if (plan.pieces > 3) put(next[3], SoftShape.CLOVER, x - large * 0.68f, y + large * 1.06f, small * 0.8f)
            }
        }
        for ((index, entry) in plan.buttons.withIndex()) {
            val (command, place) = entry
            button(context, canvas, state, command, place, tones, plan, index)
        }
        val icon = if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
        val round = if (playing) SoftShape.COOKIE9 else SoftShape.COOKIE12
        DrawnWidget.button(context, canvas, icon, plan.play, shape, round, tones, plan.play.width * 0.43f)
    }

    private fun button(
        context: Context, canvas: Canvas, state: JSONObject, command: String, place: Box, tones: Tones, plan: CoversPlan, index: Int,
    ) {
        val alpha = if (enabled(state, command)) 255 else DISABLED
        val shuffled = command == "shuffle" && state.optBoolean("shuffle")
        val loved = command == "favorite" && state.optBoolean("loved")
        val icon = when (command) {
            "previous" -> R.drawable.ic_widget_previous
            "next" -> R.drawable.ic_widget_next
            "shuffle" -> if (shuffled) R.drawable.ic_notification_shuffle_on else R.drawable.ic_notification_shuffle
            else -> if (loved) R.drawable.ic_notification_star_filled else R.drawable.ic_notification_star
        }
        val outline = Path()
        if (plan.group) {
            // Buttons of one group are round only at its ends.
            val start = if (index == 0) 22f else 8f
            val end = if (index == plan.buttons.size - 1) 22f else 8f
            val radii = floatArrayOf(start, start, end, end, end, end, start, start)
            outline.addRoundRect(place.rect(), radii, Path.Direction.CW)
        } else {
            outline.addRoundRect(place.rect(), 16f, 16f, Path.Direction.CW)
        }
        // In the row the edge of what has played runs behind the buttons, in the tonal colour.
        val fill = if (plan.form == CoversPlan.Form.ROW) tones.raised else tones.tonal
        canvas.drawPath(outline, OutsideArt.fill(fill))
        val tint = if (shuffled || loved) tones.accent else tones.onTonal
        OutsideArt.icon(context, canvas, icon, place.x, place.y, 22f, tint, alpha)
    }

    /** The cover over all of [outline], or its colour with a [note] while there is none. */
    private fun fill(
        context: Context, canvas: Canvas, cover: CoverArt, outline: Path, area: RectF, tones: Tones, note: Boolean,
    ) {
        if (cover.picture != null) {
            canvas.drawPath(outline, OutsideArt.picture(cover.picture, area))
            return
        }
        canvas.drawPath(outline, OutsideArt.fill(tones.tonal))
        if (!note) return
        val size = min(area.width(), area.height()) * 0.36f
        OutsideArt.icon(context, canvas, R.drawable.ic_widget_music, area.centerX(), area.height() * 0.4f, size, tones.onTonal)
    }

    /** The card's colour over the cover, with [alphas] at [stops] between the two heights in [from]. */
    private fun shade(canvas: Canvas, outline: Path, color: Int, from: FloatArray, alphas: IntArray, stops: FloatArray) {
        val colors = IntArray(alphas.size) { ColorUtils.setAlphaComponent(color, alphas[it]) }
        canvas.drawPath(outline, OutsideArt.fill(Color.BLACK).apply {
            shader = LinearGradient(0f, from[0], 0f, from[1], colors, stops, Shader.TileMode.CLAMP)
        })
    }
}
