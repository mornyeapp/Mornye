package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color

/** The pictures of notifications: one badge beside the words, one card below them. */
internal object NoticePictures {
    const val BADGE = 64f
    private const val WIDTH = 360f
    private const val HEIGHT = 180f

    private class Spot(val x: Float, val y: Float, val radius: Float, val soft: SoftShape)

    private val spots = listOf(
        Spot(92f, 92f, 74f, SoftShape.COOKIE9), Spot(196f, 52f, 40f, SoftShape.CLOVER),
        Spot(190f, 132f, 34f, SoftShape.COOKIE4), Spot(262f, 104f, 42f, SoftShape.FLOWER),
        Spot(276f, 34f, 26f, SoftShape.COOKIE6), Spot(330f, 60f, 32f, SoftShape.COOKIE9),
        Spot(328f, 136f, 36f, SoftShape.CLOVER), Spot(20f, 22f, 22f, SoftShape.COOKIE4),
        Spot(16f, 164f, 20f, SoftShape.CLOVER), Spot(240f, 176f, 24f, SoftShape.COOKIE6),
    )

    /** One cover in the chosen shape; [mark] says over it why it waits. */
    fun cover(
        context: Context, cover: CoverArt?, shape: CoverShape, side: Float = BADGE, mark: Int = 0,
        soft: SoftShape = SoftShape.COOKIE9,
    ): Bitmap = OutsideArt.sheet(context, side, side) { canvas ->
        val middle = side / 2
        val outline = shape.path(soft, middle, middle, middle - 0.5f)
        OutsideArt.cover(context, canvas, cover, outline, middle, middle, middle - 0.5f)
        if (mark != 0) {
            canvas.drawPath(outline, OutsideArt.fill(0x8c000000.toInt()))
            OutsideArt.icon(context, canvas, mark, middle, middle, side * 0.56f, Color.WHITE)
        }
    }

    /** A mark of the app's own, where there is no cover. */
    fun mark(context: Context, icon: Int, shape: CoverShape, side: Float = BADGE, color: Int = OutsideArt.BRAND): Bitmap =
        OutsideArt.sheet(context, side, side) { canvas ->
            val middle = side / 2
            canvas.drawPath(shape.path(SoftShape.COOKIE9, middle, middle, middle - 0.5f), OutsideArt.fill(color))
            OutsideArt.icon(context, canvas, icon, middle, middle, side * 0.52f, Color.WHITE)
        }

    /** A version's number in the app's colour. */
    fun version(context: Context, version: String, shape: CoverShape, color: Int = OutsideArt.BRAND): Bitmap =
        OutsideArt.sheet(context, BADGE, BADGE) { canvas ->
            canvas.drawPath(shape.path(SoftShape.COOKIE9, 32f, 32f, 31.5f), OutsideArt.fill(color))
            val number = version.substringBefore('-')
            OutsideArt.words(context, canvas, number, 32f, 32f, minOf(19f, 96f / number.length), Color.WHITE)
        }

    /** Up to three covers in a heap, the first in front. */
    fun pile(context: Context, covers: List<CoverArt?>, shape: CoverShape, soft: SoftShape? = null): Bitmap =
        OutsideArt.sheet(context, BADGE, BADGE) { canvas ->
            fun put(cover: CoverArt?, own: SoftShape, x: Float, y: Float, radius: Float) =
                OutsideArt.cover(context, canvas, cover, shape.path(soft ?: own, x, y, radius), x, y, radius)
            put(covers[1], SoftShape.CLOVER, 47f, 17f, 16f)
            if (covers.size > 2) put(covers[2], SoftShape.COOKIE4, 48f, 48f, 15f)
            put(covers[0], SoftShape.COOKIE9, 24f, 33f, 23.5f)
        }

    private fun tonesOf(context: Context, cover: CoverArt?, look: OutsideLook) = OutsideArt.tones(
        if (look.coverColors) cover?.seed ?: OutsideArt.BRAND else OutsideArt.BRAND, OutsideArt.isDark(context),
    )

    /** What came in as one picture; what was [lost] stays faint. */
    fun poster(context: Context, covers: List<CoverArt?>, lost: List<CoverArt?>, look: OutsideLook): Bitmap =
        OutsideArt.sheet(context, WIDTH, HEIGHT) { canvas ->
            canvas.drawColor(tonesOf(context, covers.first(), look).tonal)
            var next = 0
            spots.forEachIndexed { index, spot ->
                val missing = lost.getOrNull(if (index == 4) 0 else if (index == 6) 1 else -1)
                val cover = missing ?: covers[next++ % covers.size]
                val outline = look.shape.path(spot.soft, spot.x, spot.y, spot.radius)
                OutsideArt.cover(
                    context, canvas, cover, outline, spot.x, spot.y, spot.radius, if (missing != null) 60 else 255,
                )
            }
        }

    /** One cover with shapes in its own colours around it. */
    fun disc(context: Context, cover: CoverArt?, look: OutsideLook): Bitmap =
        OutsideArt.sheet(context, WIDTH, HEIGHT) { canvas ->
            val tones = tonesOf(context, cover, look)
            val pale = OutsideArt.fill(tones.card)
            val strong = OutsideArt.fill(tones.accent)
            canvas.drawColor(tones.tonal)
            canvas.drawPath(look.shape.path(SoftShape.CLOVER, 290f, 46f, 58f, 0.2), pale)
            canvas.drawPath(look.shape.path(SoftShape.COOKIE6, 60f, 150f, 52f), pale)
            canvas.drawPath(look.shape.path(SoftShape.FLOWER, 304f, 142f, 30f), strong)
            canvas.drawPath(look.shape.path(SoftShape.COOKIE4, 58f, 44f, 20f, 0.3), strong)
            OutsideArt.cover(context, canvas, cover, look.shape.path(SoftShape.COOKIE9, 178f, 92f, 82f), 178f, 92f, 82f)
        }
}
