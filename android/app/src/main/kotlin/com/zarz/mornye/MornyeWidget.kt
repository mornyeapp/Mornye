package com.zarz.mornye

import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.TextDirectionHeuristics
import android.text.style.AlignmentSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import kotlin.math.min
import kotlin.math.roundToInt

/** The colours of a card in the Mornye look. */
internal class MornyeColors(
    val card: Int, val words: Int, val quiet: Int,
    /** Where a card that is lighter at the top begins. */
    val top: Int? = null,
) {
    private val light = words == Color.BLACK
    val button: Int get() = if (light) GRAY else soft(0.2f)
    val capsule: Int get() = if (light) GRAY else soft(0.23f)
    val track: Int get() = soft(0.26f)
    val band: Pair<Int, Int> get() = if (light) 0x0b000000 to 0x05000000 else 0x17000000 to 0

    private fun soft(alpha: Float) = ColorUtils.setAlphaComponent(quiet, (alpha * 255).roundToInt())

    companion object {
        private const val GRAY = 0x29787880

        /** For the chosen [theme]; without one the cover's own colour, or the accent's when [idle]. */
        fun of(context: Context, theme: String?, seed: Int, idle: Boolean): MornyeColors = when (theme) {
            "light" -> plain(dark = false)
            "dark" -> plain(dark = true)
            "system" -> plain(OutsideArt.isDark(context))
            else -> if (idle) accent(OutsideLook.read(context).accent) else cover(seed)
        }

        private fun plain(dark: Boolean) = if (dark) {
            MornyeColors(0xff1c1c1e.toInt(), Color.WHITE, 0xa8ebebf5.toInt())
        } else {
            MornyeColors(Color.WHITE, Color.BLACK, 0xb83c3c43.toInt())
        }

        /** Dark enough for white words, with a light tint of the same hue for the quiet ones. */
        private fun cover(seed: Int): MornyeColors {
            val (hue, saturation) = hsl(seed)
            val card = shade(hue, min(saturation * 0.9f, 0.6f), 0.5f, 0.085)
            var light = 0.8f
            var quiet: Int
            do {
                quiet = color(hue, min(saturation * 0.8f, 0.62f), light)
                light += 0.01f
            } while (light < 1 && ColorUtils.calculateContrast(quiet, card) < 4.8)
            return MornyeColors(card, Color.WHITE, quiet)
        }

        private fun accent(accent: Int): MornyeColors {
            val (hue, saturation) = hsl(accent)
            val strong = min(saturation, 0.8f)
            // The hue goes a little further on the way down.
            fun turned(by: Float) = (hue + by) % 360
            return MornyeColors(
                shade(turned(9.5f), strong, 0.47f, 0.115), Color.WHITE, color(turned(8f), saturation, 0.92f),
                top = shade(turned(6.3f), strong, 0.61f, 0.25),
            )
        }

        private fun hsl(color: Int) = FloatArray(3).also { ColorUtils.colorToHSL(color, it) }

        private fun color(hue: Float, saturation: Float, light: Float) = ColorUtils.HSLToColor(floatArrayOf(hue, saturation, light))

        /** The hue at [light], or darker until it is at most as bright as [most]. */
        private fun shade(hue: Float, saturation: Float, light: Float, most: Double): Int {
            var at = light
            while (at > 0.05f && ColorUtils.calculateLuminance(color(hue, saturation, at)) > most) at -= 0.004f
            return color(hue, saturation, at)
        }
    }
}

/** A song or an album as a widget shows it; [press] plays it. A [text] that is a [sentence] gets smaller to fit. */
internal class MornyeEntry(
    val title: String, val text: String, val cover: CoverArt?, val label: String = "", val press: PendingIntent? = null,
    val sentence: Boolean = false,
)

internal class MornyeButton(val icon: Int, val word: String, val press: PendingIntent)

/** What a widget says: [now] with its [button], and [rows] under [head]. */
internal class MornyeCard(
    val now: MornyeEntry, val button: MornyeButton?, val head: String, val rows: List<MornyeEntry>,
    /** How far a run of downloads is, from 0 to 1. */
    val part: Float = 0f,
)

/** Draws the Mornye look of the player and downloads widgets. */
internal object MornyeWidget {
    /** How far the band goes beyond the told size, for a launcher that gives more room. */
    private const val BEYOND = 60f

    /** The corner of a cover, and of a smaller one in a list. */
    const val CORNER = 6.5f
    private const val SMALL_CORNER = 5f

    fun rtl(context: Context) =
        context.resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL

    /** [shape] is null for the rounded square of this look. */
    fun render(
        context: Context, plan: MornyePlan, card: MornyeCard, colors: MornyeColors, shape: CoverShape?, transparency: Int,
        owned: MutableList<Bitmap>?,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_mornye)
        val all = Box(0f, 0f, plan.width, plan.height)
        behind(context, views, plan, card, colors, transparency)?.let { owned?.add(it) }
        band(context, views, plan, colors)?.let { owned?.add(it) }
        val capsule = card.button?.takeIf { plan.capsule }?.let { Capsule(context, plan, it) }
        val picture = DrawnWidget.stage(context, views, all) { canvas ->
            draw(context, canvas, plan, card, colors, shape, capsule)
        }
        owned?.add(picture)

        val now = card.now
        words(context, views, R.id.player_widget_label, now.label, plan.label, plan, colors.quiet)
        words(context, views, R.id.player_widget_title, now.title, plan.title, plan, colors.words)
        val text = plan.text?.let { if (now.sentence) fitted(context, now.text, it) else it }
        words(context, views, R.id.player_widget_artist, now.text, text, plan, colors.quiet)
        val list = plan.form == MornyePlan.Form.LIST
        words(context, views, R.id.player_widget_head, card.head, plan.head.takeIf { list }, plan, colors.words)
        words(context, views, R.id.player_widget_list, card.head, plan.head.takeIf { !list }, plan, colors.quiet)
        val play = capsule?.box ?: plan.play
        views.setViewVisibility(R.id.player_widget_play_box, View.GONE)
        if (card.button != null && play != null) {
            press(
                context, views, R.id.player_widget_play_box, R.id.player_widget_play, play, plan.touch(play), all,
                card.button.press, card.button.word,
            )
        }

        views.removeAllViews(R.id.player_widget_rows)
        for ((row, entry) in plan.rows.zip(card.rows)) {
            views.addView(R.id.player_widget_rows, row(context, plan, row, entry, colors, all))
        }
        return views
    }

    private fun row(
        context: Context, plan: MornyePlan, row: MornyePlan.Row, entry: MornyeEntry, colors: MornyeColors, all: Box,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_mornye_row)
        val alone = entry.text.isEmpty()
        val label = if (alone) row.label?.lower(row.single.base - row.title.base) else row.label
        words(context, views, R.id.widget_row_label, entry.label, label, plan, colors.quiet)
        words(context, views, R.id.widget_row_title, entry.title, if (alone) row.single else row.title, plan, colors.words)
        words(context, views, R.id.widget_row_artist, entry.text, row.artist, plan, colors.quiet)
        if (entry.press != null) {
            press(
                context, views, R.id.widget_row_play_box, R.id.widget_row_play, row.play, row.touch, all, entry.press,
                "${context.getString(R.string.player_widget_play)}: ${entry.title}",
            )
        }
        return views
    }

    /** The app lays its views out from left to right, so the words themselves go to the right when [mirrored]. */
    fun sided(text: String, mirrored: Boolean): CharSequence {
        if (!mirrored) return text
        val turned = TextDirectionHeuristics.FIRSTSTRONG_LTR.isRtl(text, 0, text.length)
        val side = if (turned) Layout.Alignment.ALIGN_NORMAL else Layout.Alignment.ALIGN_OPPOSITE
        return SpannableString(text).apply {
            setSpan(AlignmentSpan.Standard(side), 0, length, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
        }
    }

    /** Puts [text] on its [line], or hides it without either. */
    private fun words(
        context: Context, views: RemoteViews, id: Int, text: String, line: Line?, plan: MornyePlan, color: Int,
    ) {
        views.setViewVisibility(id, if (line == null || text.isEmpty()) View.GONE else View.VISIBLE)
        if (line == null) return
        val density = context.resources.displayMetrics.density
        val paint = letters(DrawnWidget.scaled(context, line.size) * density)
        fun px(dp: Float) = (dp * density).roundToInt().coerceAtLeast(0)
        views.setTextViewText(id, sided(text, plan.mirrored))
        views.setTextColor(id, color)
        DrawnWidget.textSize(context, views, id, line.size)
        val top = (px(line.base) + paint.fontMetricsInt.ascent).coerceAtLeast(0)
        views.setViewPadding(id, px(line.left), top, px(plan.width - line.right), 0)
    }

    private fun fitted(context: Context, text: String, line: Line): Line {
        val width = letters(DrawnWidget.scaled(context, line.size)).measureText(text)
        return line.copy(size = line.size * (line.width / width).coerceIn(0.75f, 1f))
    }

    private fun letters(size: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        textSize = size
    }

    /** What is [drawn] in the picture takes touches from all of [touch]. */
    private fun press(
        context: Context, views: RemoteViews, box: Int, button: Int, drawn: Box, touch: Box, all: Box,
        intent: PendingIntent, description: String,
    ) {
        DrawnWidget.place(context, views, box, touch, all)
        DrawnWidget.place(context, views, button, drawn, touch)
        views.setOnClickPendingIntent(button, intent)
        views.setContentDescription(button, description)
    }

    /** The card, with a cover over all of it in one cell and a brighter top when it is idle. */
    private fun behind(
        context: Context, views: RemoteViews, plan: MornyePlan, card: MornyeCard, colors: MornyeColors, transparency: Int,
    ): Bitmap? {
        val cover = card.now.cover?.picture.takeIf { plan.form == MornyePlan.Form.CELL }
        DrawnWidget.background(views, colors.card, colors.words, if (cover != null) 0 else transparency)
        val area = RectF(0f, 0f, plan.width, plan.height)
        val outline = OutsideArt.card(area, DrawnWidget.cut(context))
        val picture = when {
            cover != null -> OutsideArt.sheet(context, plan.width, plan.height) {
                it.drawPath(outline, OutsideArt.picture(cover, area))
            }
            colors.top != null -> OutsideArt.sheet(context, plan.width, plan.height, maxScale = 1f) {
                it.drawPath(outline, fade(0f, plan.height, colors.top, colors.card))
            }
            else -> null
        }
        val alpha = playerWidgetBackgroundAlpha(transparency)
        if (cover == null && picture != null) views.setInt(R.id.player_widget_background, "setImageAlpha", 0)
        views.setInt(R.id.player_widget_cover, "setImageAlpha", if (cover == null) alpha else 255)
        DrawnWidget.fill(views, R.id.player_widget_cover, picture)
        return picture
    }

    private fun fade(from: Float, to: Float, first: Int, last: Int) = OutsideArt.fill(Color.BLACK).apply {
        shader = LinearGradient(0f, from, 0f, to, first, last, Shader.TileMode.CLAMP)
    }

    /** The darker band under the list. It goes beyond the told size, and the card cuts it at the real edges. */
    private fun band(context: Context, views: RemoteViews, plan: MornyePlan, colors: MornyeColors): Bitmap? {
        val band = plan.band
        views.setViewVisibility(R.id.player_widget_band_box, if (band == null) View.GONE else View.VISIBLE)
        if (band == null) return null
        // Before Android 12 a widget sets no sizes, so there the told size has to do.
        val sized = Build.VERSION.SDK_INT >= 31
        val beyond = if (sized) BEYOND else 0f
        val room = Box(-beyond, -beyond, plan.width + beyond, plan.height + beyond)
        val area = Box(
            if (band.left > 0) band.left else room.left, if (band.top > 0) band.top else room.top,
            if (band.right < plan.width) band.right else room.right, room.bottom,
        )
        val (first, last) = colors.band
        val end = band.top + band.height * if (last == 0) 0.78f else 1f
        val picture = OutsideArt.sheet(context, if (sized) 1f else area.width, area.height, maxScale = 1f) { canvas ->
            canvas.translate(-area.left, -area.top)
            if (!sized) canvas.clipPath(OutsideArt.card(room.rect(), DrawnWidget.corner(context)))
            canvas.drawRect(area.rect(), fade(band.top, end, first, last))
        }
        if (sized) {
            views.setViewLayoutWidth(R.id.player_widget_band_box, room.width, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.player_widget_band_box, room.height, TypedValue.COMPLEX_UNIT_DIP)
        }
        DrawnWidget.place(context, views, R.id.player_widget_band_box, area, room)
        views.setImageViewBitmap(R.id.player_widget_band, picture)
        return picture
    }

    private fun draw(
        context: Context, canvas: Canvas, plan: MornyePlan, card: MornyeCard, colors: MornyeColors, shape: CoverShape?,
        capsule: Capsule?,
    ) {
        val cell = plan.form == MornyePlan.Form.CELL
        val corner = if (plan.form == MornyePlan.Form.LIST) SMALL_CORNER else CORNER
        if (plan.pictured) art(context, canvas, card.now.cover, plan.cover, shape, SoftShape.COOKIE9, corner, colors)
        for ((index, pair) in plan.rows.zip(card.rows).withIndex()) {
            val (row, entry) = pair
            val soft = SoftShape.others[index % SoftShape.others.size]
            art(context, canvas, entry.cover, row.cover, shape, soft, SMALL_CORNER, colors)
            if (entry.press == null) continue
            round(context, canvas, R.drawable.ic_mornye_play, row.play, entry.cover, row.cover.takeIf { plan.over }, colors)
        }
        plan.sign?.let { OutsideArt.icon(context, canvas, R.drawable.ic_notification_mornye, it.x, it.y, 26.4f, colors.words) }
        plan.progress?.let { bar(canvas, it, card.part, plan.mirrored, colors) }
        val button = card.button
        val play = plan.play
        when {
            capsule != null -> capsule.draw(context, canvas, colors)
            button != null && play != null -> {
                val on = plan.cover.takeIf { cell || plan.form == MornyePlan.Form.HALF }
                round(context, canvas, button.icon, play, card.now.cover, on, colors)
            }
            cell -> OutsideArt.icon(
                context, canvas, R.drawable.ic_notification_mornye, plan.cover.x, plan.cover.y, 44f, colors.words,
            )
        }
    }

    /** A cover with its faint shadow, or a note on a plain tile. */
    private fun art(
        context: Context, canvas: Canvas, cover: CoverArt?, box: Box, shape: CoverShape?, soft: SoftShape, corner: Float,
        colors: MornyeColors,
    ) {
        val outline = shape?.path(soft, box.x, box.y, box.width / 2) ?: OutsideArt.card(box.rect(), corner)
        if (cover?.picture != null) {
            // The shadow of a picture would take its colors.
            canvas.drawPath(outline, OutsideArt.fill(colors.card).apply { setShadowLayer(8f, 0f, 2f, 0x24000000) })
            canvas.drawPath(outline, OutsideArt.picture(cover.picture, box.rect()))
            return
        }
        canvas.drawPath(outline, OutsideArt.fill(colors.button))
        OutsideArt.icon(context, canvas, R.drawable.ic_widget_music, box.x, box.y, box.width * 0.5f, colors.quiet)
    }

    /** The round button; one [on] a cover lies on darkened glass. */
    private fun round(
        context: Context, canvas: Canvas, icon: Int, box: Box, cover: CoverArt?, on: Box?, colors: MornyeColors,
    ) {
        val radius = box.width / 2
        if (on != null) {
            cover?.picture?.let { picture ->
                canvas.drawCircle(box.x, box.y, radius, glass(picture, on, box))
            }
            canvas.drawCircle(box.x, box.y, radius, OutsideArt.fill(0x59000000))
        } else {
            canvas.drawCircle(box.x, box.y, radius, OutsideArt.fill(colors.button))
        }
        val play = icon == R.drawable.ic_mornye_play
        // A triangle looks centered a little beside the middle.
        val x = box.x + if (play) box.width * 0.016f else 0f
        OutsideArt.icon(
            context, canvas, icon, x, box.y, box.width * if (play) 0.53f else 0.57f, if (on != null) Color.WHITE else colors.words,
        )
    }

    /** The part of the [picture] on [on] that lies behind [box], blurred. */
    private fun glass(picture: Bitmap, on: Box, box: Box): Paint {
        val behind = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
        Canvas(behind).apply {
            scale(48 / box.width, 48 / box.height)
            translate(-box.left, -box.top)
            drawRect(on.rect(), OutsideArt.picture(picture, on.rect()))
        }
        // Halving it step by step averages all of it.
        val small = listOf(24, 12, 6, 3).fold(behind) { last, size -> Bitmap.createScaledBitmap(last, size, size, true) }
        return OutsideArt.picture(small, box.rect()).apply {
            colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(1.4f) })
        }
    }

    private fun bar(canvas: Canvas, box: Box, part: Float, mirrored: Boolean, colors: MornyeColors) {
        val radius = box.height / 2
        canvas.save()
        canvas.clipPath(Path().apply { addRoundRect(box.rect(), radius, radius, Path.Direction.CW) })
        canvas.drawRect(box.rect(), OutsideArt.fill(colors.track))
        val done = box.width * part.coerceIn(0f, 1f)
        val left = if (mirrored) box.right - done else box.left
        canvas.drawRect(left, box.top, left + done, box.bottom, OutsideArt.fill(colors.words))
        canvas.restore()
    }

    /** The button with its word, as wide as that; without room for the word it is the icon alone. */
    private class Capsule(context: Context, private val plan: MornyePlan, private val button: MornyeButton) {
        private val paint = letters(DrawnWidget.scaled(context, 13f))
        private val size = if (button.icon == R.drawable.ic_mornye_play) 14f else 16f

        /** The icon's own width in its square. */
        private val mark = size * when (button.icon) {
            R.drawable.ic_mornye_play -> 0.633f
            R.drawable.ic_mornye_pause -> 0.512f
            else -> 0.67f
        }
        private val room = plan.play!!
        private val whole = 12.5f + mark + 7 + paint.measureText(button.word) + 17
        private val word = whole <= room.width
        val box: Box = (if (word) whole else mark + 28).let {
            if (plan.mirrored) room.copy(left = room.right - it) else room.copy(right = room.left + it)
        }

        fun draw(context: Context, canvas: Canvas, colors: MornyeColors) {
            canvas.drawPath(OutsideArt.card(box.rect(), box.height / 2), OutsideArt.fill(colors.capsule))
            val aside = if (word) 12.5f + mark / 2 else box.width / 2
            val x = if (plan.mirrored) box.right - aside else box.left + aside
            OutsideArt.icon(context, canvas, button.icon, x, box.y, size, colors.words)
            if (!word) return
            paint.color = colors.words
            val from = if (plan.mirrored) box.left + 17 else box.left + 12.5f + mark + 7
            canvas.drawText(button.word, from, box.y - (paint.ascent() + paint.descent()) / 2, paint)
        }
    }
}
