package com.zarz.mornye

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Words of [size] that stand on the height [base], in dp. */
internal data class Line(val left: Float, val base: Float, val right: Float, val size: Float) {
    val width: Float get() = right - left

    fun lower(by: Float) = copy(base = base + by)
}

/**
 * Where everything of a widget in the Mornye look goes at [width] by
 * [height] dp. [list] entries could follow in the darker band, and [recent]
 * ones, what plays now included, fill the tallest widget. A run of downloads
 * has a [bar], a widget with nothing to do no [action], and [bare] rows have
 * no button.
 */
internal class MornyePlan(
    val width: Float, val height: Float, private val list: Int, private val recent: Int = 0,
    private val artist: Boolean = true, private val action: Boolean = true, private val bar: Boolean = false,
    val bare: Boolean = false, val mirrored: Boolean = false,
) {
    enum class Form {
        /** One cell: the cover with the button over it. */
        CELL,

        /** Half a row: the button over a small cover, the words beside it. */
        HALF,
        ROW,

        /** The words beside the cover. */
        BESIDE,

        /** Like [BESIDE], with the band on the right. */
        WIDE,

        /** The words below the cover, with the band below them where there is room. */
        COLUMN,

        /** A tablet's: like [COLUMN], with the band on the right. */
        LARGE,

        /** Like [BESIDE], with the band below. */
        STACK,

        /** One list from top to bottom. */
        LIST,
    }

    /** An entry of the list; [single] is where its title goes when it has no second line. */
    class Row(
        val cover: Box, val label: Line?, val title: Line, val artist: Line, val single: Line, val play: Box, val touch: Box,
    )

    var form: Form = form()
        private set
    var cover = Box(0f, 0f, width, height)
        private set
    var label: Line? = null
        private set
    var title: Line? = null
        private set
    var text: Line? = null
        private set
    var progress: Box? = null
        private set

    /** The round button, or the room for the capsule when [capsule]. */
    var play: Box? = null
        private set
    var capsule = false
        private set

    /** The app's sign in the corner. */
    var sign: Box? = null
        private set
    var band: Box? = null
        private set

    /** The words above the list. */
    var head: Line? = null
        private set
    var rows: List<Row> = emptyList()
        private set

    /** One cell shows the cover behind everything, and half a row with nothing to do has no room for a tile. */
    val pictured: Boolean get() = form != Form.CELL && (form != Form.HALF || action)

    /** Buttons of the rows lie on their covers. */
    val over: Boolean get() = !bare && band.let { it != null && it.width < NARROW_BAND }

    init {
        when (form) {
            Form.CELL -> play = Box.around(width / 2, height / 2, min(18f, min(width, height) / 2 - 4))
            Form.HALF -> half()
            Form.ROW -> row()
            Form.BESIDE -> {
                sign = signAt(M)
                val most = max(width * 0.55f, width - 232).coerceAtMost(width - 3 * M - LEAST_WORDS)
                beside(min(height - 2 * M, most), width - M)
            }
            Form.WIDE -> {
                val from = (width * 0.57f).roundToInt().toFloat()
                sign = signAt(M)
                beside(min(height - 2 * M, from - 112), from - 10)
                val each = min(56f, (height - 40 - M - 11) / 2)
                listOnRight(from, min(2, list), each, 2)
            }
            Form.LARGE -> {
                val from = (width * 0.44f).roundToInt().toFloat()
                sign = signAt(M)
                column(from, height, signed = false)
                listOnRight(from, min(4, list), min(56f, (height - 40 - M - 27) / 4), 4)
            }
            Form.STACK -> stack(stacked())
            Form.COLUMN -> columnWithList()
            Form.LIST -> entries()
        }
        if (!action) play = null
        if (mirrored) mirror()
    }

    private fun form(): Form = when {
        width < 130 -> Form.CELL
        height < 130 -> if (width < 250) Form.HALF else Form.ROW
        width < 300 && height < 300 -> when {
            // Low ones have no room for words below a cover.
            width >= 230 && width > height * 1.45f -> Form.BESIDE
            height < 150 -> Form.HALF
            else -> Form.COLUMN
        }
        height < 240 -> if (width >= 470 && list > 0) Form.WIDE else Form.BESIDE
        // A phone set to small text is as wide in dp as a tablet, so the shape counts too.
        width >= 470 && height < width * 0.9f -> if (list > 0) Form.LARGE else Form.BESIDE
        width >= 300 && height >= 480 && recent >= 3 -> Form.LIST
        width >= 300 && list > 0 && stacked().fits -> Form.STACK
        width > height * 1.15f -> Form.BESIDE
        else -> Form.COLUMN
    }

    private fun half() {
        val side = min(height - 24, width * 0.42f)
        cover = Box(12f, (height - side) / 2, 12 + side, (height + side) / 2)
        play = Box.around(cover.x, cover.y, min(16f, side / 2))
        val left = if (pictured) cover.right + 12 else M
        if (artist) {
            title = Line(left, height / 2 - 3, width - 10, 14f)
            text = Line(left, height / 2 + 15, width - 10, 14f)
        } else {
            title = Line(left, height / 2 + 5, width - 10, 14f)
        }
    }

    private fun row() {
        val low = height < 64
        val edge = if (low) 8f else 12f
        val middle = height / 2
        cover = Box(edge, edge, height - edge, height - edge)
        play = Box.around(width - 34, middle, min(18f, middle - 6))
        val left = cover.right + 12
        val end = width - if (action) 62 else 16
        if (bar) {
            title = Line(left, middle + if (low) -3 else 4, end, 15f)
            progress = Box(left, middle + if (low) 8 else 17, end - 4, middle + if (low) 12 else 21)
        } else {
            val down = if (artist) 0f else 9.5f
            title = Line(left, middle + down + if (low) -3.4f else 3f, end, 15f)
            if (artist) text = Line(left, middle + if (low) 14.7f else 21.3f, end, 15f)
        }
        if (!low) label = Line(left, middle - 14.5f + if (artist || bar) 0f else 9.5f, end + 2, 11f)
    }

    /** A cover of [side] on the left and the words up to [end], which close 5 above its foot. */
    private fun beside(side: Float, end: Float, top: Float = (height - side) / 2) {
        cover = Box(M, top, M + side, top + side)
        val left = cover.right + M
        val button = cover.bottom + if (action) -31f else 6f
        val lift = if (bar) 15f else 0f
        val drop = if (artist) 0f else 19.9f
        // Beside the sign the words end earlier.
        fun line(base: Float, size: Float) =
            Line(left, base, if (sign != null && end > width - 43 && base - size < 40) width - 43 else end, size)
        label = line(button - 52.7f - lift + drop, 11f)
        title = line(button - 30.9f - lift + drop, 17f)
        if (artist) text = line(button - 11 - lift, 17f)
        if (bar) progress = Box(left, button - 14, min(end, left + 170), button - 10)
        play = Box(left, button, end, button + CAPSULE)
        capsule = true
    }

    /** The cover with the words below it, in the first [across] by [down] dp. */
    private fun column(across: Float, down: Float, signed: Boolean) {
        val small = across < 300 && signed
        val tail = tail(small)
        val room = down - M - tail
        var side = min(across - 2 * M, room)
        var top = M + (room - side) / 2
        var button = 0f
        if (signed && side > across - BESIDE_SIGN) {
            if (room - side < SIGN_ROOM) {
                // The cover is narrower, and the button stays at the foot.
                side = min(across - BESIDE_SIGN, room)
                top = M
                button = down - M - CAPSULE
            } else {
                top = M + max(SIGN_ROOM, (room - side) / 2)
            }
        }
        cover = Box(M, top, M + side, top + side)
        val foot = cover.bottom
        val end = across - M
        if (button == 0f) button = foot + tail - M - CAPSULE
        if (small) {
            title = Line(M, foot + if (artist) 17f else 25f, end, 13f)
            if (artist) text = Line(M, foot + 33.5f, end, 13f)
        } else {
            val drop = if (artist) 0f else 10f
            label = Line(M, foot + 19.7f + drop, end, 11f)
            title = Line(M, foot + 40.4f + drop, end, 17f)
            if (artist) text = Line(M, foot + 60.7f, end, 17f)
            if (bar) progress = Box(M, foot + 70, min(end, M + 230), foot + 74)
        }
        play = Box(M, button, end, button + CAPSULE)
        capsule = true
    }

    /** From the cover's foot to the end of the words, the margin included. */
    private fun tail(small: Boolean) = if (small) 86f else if (bar) 129f else 114f

    private fun columnWithList() {
        sign = signAt(M)
        val small = width < 300
        val each = if (small) 48f else 56f
        fun listed(count: Int, gap: Float) = 32 + count * each + (count - 1) * gap + M
        val least = M + tail(small) + min(width - BESIDE_SIGN, if (small) 96f else 150f)
        val count = (min(5, list) downTo 1).firstOrNull { height - listed(it, 11f) >= least } ?: 0
        if (count == 0) return column(width, height, signed = true)
        val spare = height - listed(count, 11f) - M - tail(small) - (width - BESIDE_SIGN)
        val gap = 11 + if (count > 1) (spare / (count - 1)).coerceIn(0f, 13f) else 0f
        val from = height - listed(count, gap)
        column(width, from, signed = true)
        listBelow(from, count, each, gap)
    }

    /** The measures of [Form.STACK]; it [fits] while cover and words both have room. */
    private inner class Stacked {
        private val gap = if (height < 376) 8.5f else 11f
        val count = min(min(if (height < 480) 3 else 4, list), ((height - 180) / 58).toInt())
        val side = when {
            count == 3 && height < 480 -> if (height < 376) 112f else 116f
            else -> height - 76 - count * 56 - (count - 1) * gap
        }
        val from = side + 28
        private val room = height - from - 32 - M
        val each = if (count > 0) min(60f, (room - (count - 1) * gap) / count) else 0f
        val between = if (count > 1) (room - count * each) / (count - 1) else 0f
        val fits = count > 0 && side >= 80 && side <= width - 140
    }

    private fun stacked() = Stacked()

    private fun stack(sizes: Stacked) {
        sign = signAt(M)
        beside(sizes.side, width - M, top = M)
        listBelow(sizes.from, sizes.count, sizes.each, sizes.between)
    }

    private fun listBelow(from: Float, count: Int, each: Float, gap: Float) {
        band = Box(0f, from, width, height)
        head = Line(M, from + 21.4f, width - M, 11f)
        rows = List(count) { entry(0f, from + 32 + it * (each + gap), each, each + gap) }
    }

    /** The band from [from] on, whose rows are placed as if there were [full] of them. */
    private fun listOnRight(from: Float, count: Int, each: Float, full: Int) {
        band = Box(from, 0f, width, height)
        head = Line(from + M, 27f, width - 44, 11f)
        val gap = min((height - 40 - M - full * each) / (full - 1), MOST_GAP)
        rows = List(count) { entry(from, 40 + it * (each + gap), each, each + gap) }
    }

    /** One row of the band that starts at [from], [pitch] below the one before. */
    private fun entry(from: Float, top: Float, side: Float, pitch: Float): Row {
        val picture = Box(from + M, top, from + M + side, top + side)
        val left = picture.right + 12
        val y = picture.y
        val end = width - if (over) 10f else if (bare) M else 48f
        val play = if (over) Box.around(picture.x, y, 14f) else Box.around(width - 24, y, 14f)
        return Row(
            picture, null, Line(left, y - 3.4f, end, 15f), Line(left, y + 14.7f, end, 15f), Line(left, y + 5.4f, end, 15f),
            play, touch(play, pitch),
        )
    }

    /** What plays now is the first of the entries. */
    private fun entries() {
        val side = 74f
        val room = height - 69.5f - side
        val count = min((room / 90).roundToInt() + 1, recent)
        val step = min(room / (count - 1), 120f)
        head = Line(LIST_M, 32.8f, width - 71, 17f)
        sign = signAt(LIST_M - 2)
        val all = List(count) {
            val picture = Box(LIST_M, 51 + it * step, LIST_M + side, 51 + it * step + side)
            val left = picture.right + 20.5f
            val y = picture.y
            val play = Box.around(width - 27, y, 14f)
            Row(
                picture, Line(left, y - 14.5f, width - 54, 11f), Line(left, y + 3, width - 54, 15f),
                Line(left, y + 21.3f, width - 54, 15f), Line(left, y + 12.5f, width - 54, 15f), play, touch(play, step),
            )
        }
        val now = all.first()
        cover = now.cover
        label = if (artist) now.label else now.label?.lower(9.5f)
        title = if (artist) now.title else now.single
        if (artist) text = now.artist
        play = now.play
        rows = all.drop(1)
    }

    /** The capsule [drawn] in [play], or a round button, takes touches from around it too. */
    fun touch(drawn: Box, pitch: Float = TOUCH): Box {
        val across = max(TOUCH - drawn.width, 0f) / 2
        val down = max(min(TOUCH, pitch) - drawn.height, 0f) / 2
        return Box(
            max(0f, drawn.left - across), max(0f, drawn.top - down),
            min(width, drawn.right + across), min(height, drawn.bottom + down),
        )
    }

    private fun signAt(edge: Float) = Box(width - edge - 19, edge, width - edge, edge + 22)

    /** For languages written from right to left. */
    private fun mirror() {
        val edge = width
        fun Box.turned() = Box(edge - right, top, edge - left, bottom)
        fun Line.turned() = copy(left = edge - right, right = edge - left)
        cover = cover.turned()
        label = label?.turned()
        title = title?.turned()
        text = text?.turned()
        progress = progress?.turned()
        play = play?.turned()
        sign = sign?.turned()
        band = band?.turned()
        head = head?.turned()
        rows = rows.map {
            Row(
                it.cover.turned(), it.label?.turned(), it.title.turned(), it.artist.turned(), it.single.turned(),
                it.play.turned(), it.touch.turned(),
            )
        }
    }

    companion object {
        const val CAPSULE = 26f
        private const val M = 16f
        private const val LIST_M = 19f

        /** What the sign and the margins beside it take from a cover's width. */
        private const val BESIDE_SIGN = 59f

        /** What the sign takes from the height when the cover lies below it. */
        private const val SIGN_ROOM = 28f
        private const val LEAST_WORDS = 84f
        private const val NARROW_BAND = 220f
        private const val MOST_GAP = 28f
        private const val TOUCH = 48f
    }
}
