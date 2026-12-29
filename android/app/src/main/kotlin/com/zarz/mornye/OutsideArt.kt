package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import androidx.core.graphics.ColorUtils
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

private const val POINTS = 96
private const val TURN = PI * 2

/** The app's soft shapes (onboarding_shapes.dart), for its notifications and widgets. */
internal enum class SoftShape(private val size: Double, private val outline: (Double) -> Double) {
    CIRCLE(0.94, { 1.0 }),
    SQUARE(1.12, corners(4, 9.0, -TURN / 8)),
    COOKIE4(1.0, scallops(4, 0.11)),
    COOKIE6(1.0, scallops(6, 0.09)),
    COOKIE9(1.0, scallops(9, 0.08)),
    COOKIE12(1.0, scallops(12, 0.055)),
    CLOVER(1.04, petals(4, 0.5, 0.5, 0.0, TURN / 8)),
    FLOWER(1.0, petals(8, 0.68, 0.33, 0.72, 0.0));

    /** Distances from the middle, clockwise from the top; the widest is about 1. */
    val radii: DoubleArray by lazy {
        val raw = DoubleArray(POINTS) { outline(it / POINTS.toDouble() * TURN) }
        val widest = raw.max()
        DoubleArray(POINTS) { raw[it] / widest * size }
    }

    fun path(cx: Float, cy: Float, radius: Float, turn: Double = 0.0): Path {
        val xs = FloatArray(POINTS)
        val ys = FloatArray(POINTS)
        for (i in 0 until POINTS) {
            val angle = i / POINTS.toDouble() * TURN + turn
            xs[i] = cx + (sin(angle) * radii[i] * radius).toFloat()
            ys[i] = cy - (cos(angle) * radii[i] * radius).toFloat()
        }
        return Path().apply {
            moveTo((xs[POINTS - 1] + xs[0]) / 2, (ys[POINTS - 1] + ys[0]) / 2)
            for (i in 0 until POINTS) {
                val next = (i + 1) % POINTS
                quadTo(xs[i], ys[i], (xs[i] + xs[next]) / 2, (ys[i] + ys[next]) / 2)
            }
            close()
        }
    }

    companion object {
        /** The shapes beside the running song, in the order they take turns. */
        val others = listOf(CLOVER, COOKIE4, COOKIE6, FLOWER)
    }
}

private fun scallops(count: Int, depth: Double): (Double) -> Double =
    { angle -> 1 - depth + depth * cos(count * angle) }

private fun corners(sides: Int, sharpness: Double, start: Double): (Double) -> Double = { angle ->
    var sum = 0.0
    for (i in 0 until sides) {
        val toward = cos(angle - (start + (i + 0.5) * TURN / sides))
        if (toward > 0) sum += toward.pow(sharpness)
    }
    sum.pow(-1 / sharpness)
}

private fun petals(
    count: Int, distance: Double, radius: Double, middle: Double, start: Double,
): (Double) -> Double = { angle ->
    var sum = 0.0
    for (i in 0..count) {
        val petal = i < count
        val size = if (petal) radius else middle
        val away = if (petal) distance else 0.0
        val at = if (petal) start + i * TURN / count else 0.0
        val side = away * sin(angle - at)
        val inside = size * size - side * side
        if (size == 0.0 || inside <= 0) continue
        val reach = away * cos(angle - at) + sqrt(inside)
        if (reach > 0) sum += reach.pow(14.0)
    }
    sum.pow(1 / 14.0)
}

/** The outline a cover gets for the chosen [CoverShape]; [soft] is its own shape among the others. */
internal fun CoverShape.path(soft: SoftShape, cx: Float, cy: Float, radius: Float, turn: Double = 0.0): Path = when (this) {
    CoverShape.SHAPES -> soft.path(cx, cy, radius, turn)
    CoverShape.CIRCLE -> Path().apply { addCircle(cx, cy, radius * 0.96f, Path.Direction.CW) }
    CoverShape.ROUNDED -> Path().apply {
        val half = radius * 0.92f
        addRoundRect(cx - half, cy - half, cx + half, cy + half, half * 0.44f, half * 0.44f, Path.Direction.CW)
    }
}

/** The colours of a card in one hue. */
internal data class Tones(
    val card: Int,
    val on: Int,
    val soft: Int,
    val accent: Int,
    val onAccent: Int,
    val tonal: Int,
    val onTonal: Int,
    /** A button on [tonal]. */
    val raised: Int,
) {
    val track: Int get() = ColorUtils.setAlphaComponent(on, 0x26)
}

internal object OutsideArt {
    const val BRAND = 0xff0b5a60.toInt()

    /** Launchers draw widgets at the screen's density; more than this only costs memory. */
    private const val MAX_SCALE = 2.625f

    fun fill(color: Int) = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { this.color = color }

    /** A picture of [width] by [height] dp; [draw] works in dp. */
    fun sheet(context: Context, width: Float, height: Float, maxScale: Float = MAX_SCALE, draw: (Canvas) -> Unit): Bitmap {
        val scale = min(context.resources.displayMetrics.density, maxScale)
        val bitmap = Bitmap.createBitmap(
            max(1, (width * scale).toInt()), max(1, (height * scale).toInt()), Bitmap.Config.ARGB_8888,
        )
        val canvas = Canvas(bitmap)
        canvas.scale(scale, scale)
        draw(canvas)
        return bitmap
    }

    fun card(area: RectF, corner: Float) = Path().apply {
        val radius = min(corner, min(area.width(), area.height()) / 2)
        addRoundRect(area, radius, radius, Path.Direction.CW)
    }

    /** Paints [picture] so that it covers [area], cut at the longer side. */
    fun picture(picture: Bitmap, area: RectF): Paint = fill(Color.BLACK).apply {
        val scale = max(area.width() / picture.width, area.height() / picture.height)
        shader = BitmapShader(picture, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
            setLocalMatrix(Matrix().apply {
                setScale(scale, scale)
                postTranslate(area.centerX() - picture.width * scale / 2, area.centerY() - picture.height * scale / 2)
            })
        }
    }

    /** One song's cover in [outline], or a note on its colour while there is none. */
    fun cover(
        context: Context, canvas: Canvas, cover: CoverArt?, outline: Path,
        cx: Float, cy: Float, radius: Float, alpha: Int = 255,
    ) {
        if (cover?.picture != null) {
            val paint = picture(cover.picture, RectF(cx - radius, cy - radius, cx + radius, cy + radius))
            paint.alpha = alpha
            canvas.drawPath(outline, paint)
            return
        }
        val tones = tones(cover?.seed ?: BRAND, dark = true)
        canvas.drawPath(outline, fill(tones.tonal).apply { this.alpha = alpha })
        icon(context, canvas, R.drawable.ic_widget_music, cx, cy, radius * 0.9f, tones.onTonal, alpha)
    }

    fun icon(
        context: Context, canvas: Canvas, res: Int, cx: Float, cy: Float, size: Float, color: Int, alpha: Int = 255,
    ) {
        val drawable = context.getDrawable(res)?.mutate() ?: return
        // Drawn four times larger, or the whole numbers of its bounds would show.
        drawable.setBounds(0, 0, (size * 4).toInt(), (size * 4).toInt())
        drawable.setTint(color)
        drawable.alpha = alpha
        canvas.save()
        canvas.translate(cx - size / 2, cy - size / 2)
        canvas.scale(0.25f, 0.25f)
        drawable.draw(canvas)
        canvas.restore()
    }

    /** A line that waves up to [part] and lies flat after it; still when [height] is 0. */
    fun wave(
        canvas: Canvas, from: Float, to: Float, y: Float, part: Float,
        stroke: Float, height: Float, length: Float, color: Int, track: Int,
    ) {
        val paint = fill(color).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        val start = from + stroke / 2
        val end = to - stroke / 2
        val split = start + (end - start) * part.coerceIn(0f, 1f)
        val rest = if (part > 0) split + stroke * 1.6f else start
        if (part < 1 && rest < end) {
            paint.color = track
            canvas.drawLine(rest, y, end, y, paint)
            canvas.drawCircle(end, y, stroke * 0.38f, fill(color))
        }
        if (part <= 0) return
        paint.color = color
        val line = Path()
        var x = start
        line.moveTo(x, y)
        while (x < split) {
            x = min(x + 1, split)
            val swell = min(1f, min((x - start) / length * 2, (split - x) / length * 2))
            line.lineTo(x, y + (sin((x - start) / length * TURN) * height * swell).toFloat())
        }
        canvas.drawPath(line, paint)
    }

    /** The finished part of a card that fills up; it ends in a wave of [height]. */
    fun pour(area: RectF, part: Float, height: Float): Path {
        val path = Path()
        if (part <= 0) return path
        if (part >= 1) return path.apply { addRect(area, Path.Direction.CW) }
        val x = area.left + area.width() * part
        path.moveTo(area.left, area.top)
        for (i in 0..40) {
            val along = i / 40f
            path.lineTo(x + (sin(along * TURN - PI / 2) * height).toFloat(), area.top + area.height() * along)
        }
        path.lineTo(area.left, area.bottom)
        path.close()
        return path
    }

    private var digits: Typeface? = null

    /** The app's own round digits. */
    fun digits(context: Context): Typeface = digits ?: runCatching {
        check(Build.VERSION.SDK_INT >= 26)
        Typeface.Builder(context.assets, "flutter_assets/assets/fonts/GoogleSansFlex.ttf")
            .setFontVariationSettings("'wght' 700, 'ROND' 100").build()
    }.getOrNull().let { it ?: Typeface.create("sans-serif", Typeface.BOLD) }.also { digits = it }

    fun words(context: Context, canvas: Canvas, text: String, cx: Float, cy: Float, size: Float, color: Int, alpha: Int = 255) {
        val paint = fill(color).apply {
            typeface = digits(context)
            textSize = size
            textAlign = Paint.Align.CENTER
            this.alpha = alpha
        }
        canvas.drawText(text, cx, cy - (paint.ascent() + paint.descent()) / 2, paint)
    }

    private fun tone(hue: Float, saturation: Float, lightness: Float) =
        ColorUtils.HSLToColor(floatArrayOf(hue, saturation.coerceIn(0f, 1f), lightness))

    /** The strongest colour of a cover: its most common hue, by how colourful it is. */
    fun seed(picture: Bitmap): Int {
        val weights = FloatArray(24)
        val sums = Array(24) { FloatArray(3) }
        val hsl = FloatArray(3)
        val step = max(1, picture.width / 40)
        for (y in 0 until picture.height step step) {
            for (x in 0 until picture.width step step) {
                val color = picture.getPixel(x, y)
                ColorUtils.colorToHSL(color, hsl)
                val weight = hsl[1] * hsl[1] * (1 - abs(hsl[2] - 0.5f))
                val slot = (hsl[0] / 15).toInt() % 24
                weights[slot] += weight
                sums[slot][0] += Color.red(color) * weight
                sums[slot][1] += Color.green(color) * weight
                sums[slot][2] += Color.blue(color) * weight
            }
        }
        val best = weights.indices.maxBy { weights[it] }
        // Black and white covers have no hue to take.
        if (weights[best] < 0.5f) return 0xff777780.toInt()
        val sum = sums[best]
        return Color.rgb(
            (sum[0] / weights[best]).toInt(), (sum[1] / weights[best]).toInt(), (sum[2] / weights[best]).toInt(),
        )
    }

    fun tones(seed: Int, dark: Boolean): Tones {
        val hsl = FloatArray(3)
        ColorUtils.colorToHSL(seed, hsl)
        val (hue, s) = hsl
        // A gray cover keeps a gray card, a faint one gets a little more colour.
        val least = if (s < 0.08f) s else 0.3f
        return if (dark) Tones(
            card = tone(hue, min(s, 0.40f), 0.17f),
            on = tone(hue, min(s, 0.30f), 0.95f),
            soft = tone(hue, min(s, 0.22f), 0.77f),
            accent = tone(hue, s.coerceIn(least, 0.75f), 0.80f),
            onAccent = tone(hue, min(s, 0.55f), 0.15f),
            tonal = tone(hue, min(s, 0.38f), 0.28f),
            onTonal = tone(hue, min(s, 0.40f), 0.92f),
            raised = tone(hue, min(s, 0.36f), 0.37f),
        ) else Tones(
            card = tone(hue, s.coerceIn(least, 0.75f), 0.89f),
            on = tone(hue, min(s, 0.35f), 0.11f),
            soft = tone(hue, min(s, 0.22f), 0.31f),
            accent = tone(hue, s.coerceIn(least, 0.6f), 0.34f),
            onAccent = Color.WHITE,
            tonal = tone(hue, s.coerceIn(least, 0.6f), 0.81f),
            onTonal = tone(hue, min(s, 0.5f), 0.14f),
            raised = tone(hue, s.coerceIn(least, 0.5f), 0.71f),
        )
    }

    /** A cover's colour, strong enough for a thin line on the system's card. */
    fun lively(seed: Int, dark: Boolean): Int {
        val hsl = FloatArray(3)
        ColorUtils.colorToHSL(seed, hsl)
        val least = if (hsl[1] < 0.08f) hsl[1] else 0.45f
        return tone(hsl[0], hsl[1].coerceIn(least, 0.85f), if (dark) 0.66f else 0.48f)
    }

    fun isDark(context: Context) = context.resources.configuration.uiMode and
        android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
}
