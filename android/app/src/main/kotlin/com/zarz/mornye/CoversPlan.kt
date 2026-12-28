package com.zarz.mornye

import android.graphics.RectF
import kotlin.math.max
import kotlin.math.min

/** An area in dp. */
internal data class Box(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top
    val x: Float get() = (left + right) / 2
    val y: Float get() = (top + bottom) / 2

    fun rect() = RectF(left, top, right, bottom)

    companion object {
        fun around(x: Float, y: Float, radius: Float) = Box(x - radius, y - radius, x + radius, y + radius)
    }
}

/**
 * Where everything of the player widget's Covers layout goes at [width] by
 * [height] dp, with [next] songs that could follow.
 */
internal class CoversPlan(val width: Float, val height: Float, next: Int, artist: Boolean) {
    enum class Form {
        /** One cell: the cover with Play over it. */
        CELL,

        /** Half a row: the cover behind the words, Play beside them. */
        HALF,

        /** A row that fills up as the song goes on. */
        ROW,

        /** The cover fills it, Play in its corner. */
        SQUARE,

        /** The cover and what follows on the left, the song on the right. */
        WIDE,

        /** A tablet's: like [WIDE], with the next songs as a list. */
        LARGE,

        /** The cover on top, the next songs below. */
        TALL,
    }

    val form: Form = when {
        width < 130 -> Form.CELL
        height < 130 -> if (width < 250) Form.HALF else Form.ROW
        width < 300 && height < 300 -> Form.SQUARE
        width >= 300 && height < 290 -> Form.WIDE
        // A phone set to small text is as wide in dp as a tablet, so the shape counts too.
        width >= 470 && height < width * 0.9f -> Form.LARGE
        else -> Form.TALL
    }

    /** The cover fills the widget or its width, behind everything else. */
    val filled: Boolean = form == Form.CELL || form == Form.HALF || form == Form.SQUARE || form == Form.TALL

    /** Small covers of the next songs around the running one. */
    val pieces: Int = when (form) {
        Form.WIDE -> if (width >= 330) min(next, 2) else 0
        Form.LARGE -> min(next, 4)
        else -> 0
    }

    /** Next songs as rows with their names. */
    val rows: Int = when (form) {
        Form.LARGE -> ((height - 206) / ROW_HEIGHT).toInt().coerceIn(0, min(next, 4))
        // The cover never shrinks to a strip; a fourth song comes only where it would be taller than wide.
        Form.TALL -> ((height - 180 - max(150f, width * 0.4f)) / ROW_HEIGHT).toInt()
            .coerceIn(0, min(next, if (height - 180 - 3 * ROW_HEIGHT > width) 4 else 3))
        else -> 0
    }
    val rowsArea: Box

    /** The square the running cover and its pieces share, or the whole cover where it fills the width. */
    val picture: Box

    /** What keeps its size whatever room the widget has: all of it, or what is below the cover. */
    val stage: Box
    val text: Box
    val play: Box

    /** Commands beside Play. They touch each other when they are a [group]. */
    val buttons: List<Pair<String, Box>>
    val group: Boolean

    /** The progress line, or the row that fills up. */
    val line: Box?
    val times: Box?
    val titleSize: Float
    val artistSize: Float

    init {
        val all = Box(0f, 0f, width, height)
        val middle = height / 2
        val alone = if (artist) 0f else 8f
        var picture = all
        var rowsArea = all
        var buttons = emptyList<Pair<String, Box>>()
        var group = false
        var line: Box? = null
        var times: Box? = null
        val text: Box
        val play: Box
        val sizes: Pair<Float, Float>
        when (form) {
            Form.CELL -> {
                play = Box.around(width / 2, middle, min(width, height) * 0.29f)
                text = all
                sizes = 14f to 12f
            }
            Form.HALF -> {
                // In the narrowest one Play leaves room for the words.
                val radius = min(min(28f, middle - 8), width * 0.16f)
                play = Box.around(width - 10 - radius, middle, radius)
                text = Box(16f, middle - 17 + alone, width - radius * 2 - 14, height)
                sizes = 15f to 12f
            }
            Form.ROW -> {
                val radius = min(28f, middle - 6)
                val skips = width >= 300
                val end = width - 38
                picture = Box(8f, 8f, height - 8, height - 8)
                play = Box.around(if (skips) end - 52 else end, middle, radius)
                val half = min(22f, middle)
                if (skips) buttons = listOf("next" to Box(end - 20, middle - half, end + 20, middle + half))
                text = Box(height + 4, middle - 19 + alone, width - if (skips) 122 else 76, height)
                line = all
                sizes = 16f to 13f
            }
            Form.SQUARE -> {
                val radius = min(26f, width * 0.16f)
                play = Box.around(width - 12 - radius, height - 12 - radius, radius)
                text = Box(16f, height - 57 + alone, width - radius * 2 - 20, height)
                sizes = 17f to 13f
            }
            Form.WIDE -> {
                val side = min(height, if (width >= 460) 206f else min(190f, width * 0.46f))
                val left = if (pieces > 0) side * 1.13f else side * 0.94f
                val bottom = height - 42
                picture = Box(0f, middle - side / 2, side, middle + side / 2)
                play = Box.around(width - 44, bottom, 28f)
                group = width >= 480
                buttons = if (group) {
                    row(commands, left, bottom, min(60f, (play.left - left - 14) / 4))
                } else {
                    val half = min(22f, (play.left - left - 6) / 4)
                    fun at(x: Float) = Box(x - half, bottom - 22, x + half, bottom + 22)
                    listOf("previous" to at(left + half), "next" to at(left + half * 3 + 4))
                }
                text = Box(left, if (height > 165) 22f else 16f, width - 16, height)
                line = lineAt(left, width - 18, middle + if (height > 165) 3 else -4)
                sizes = 20f to 14f
            }
            Form.LARGE -> {
                val side = min(height, width * 0.46f)
                val left = side + 8
                // Room the song and the list leave goes above and below, not between them.
                val top = max(0f, height - if (rows > 0) 266 + rows * ROW_HEIGHT else 204f) / 2
                picture = Box(0f, middle - side / 2, side, middle + side / 2)
                play = Box.around(width - 52, top + 158, 28f)
                group = true
                buttons = row(commands, left, top + 158, min(64f, (width - 98 - left) / 4))
                text = Box(left + 2, top + 24, width - 24, height)
                line = lineAt(left, width - 24, top + 92)
                times = Box(left + 2, top + 104, width - 24, top + 122)
                rowsArea = Box(left - 8, 0f, width - 16, height - 12 - top)
                sizes = 24f to 15f
            }
            Form.TALL -> {
                val wide = width >= 300
                val below = (if (wide) 174 else 170) + rows * ROW_HEIGHT + if (rows > 0) 6 else 0
                val top = height - below
                picture = Box(0f, 0f, width, top)
                // Too narrow for Play beside the words, it goes between the skips.
                val narrow = width < 190
                group = !narrow
                if (narrow) {
                    play = Box.around(width / 2, top + 134, 26f)
                    if (width >= 160) {
                        buttons = listOf("previous" to square(width / 2 - 52, top + 134), "next" to square(width / 2 + 52, top + 134))
                    }
                } else {
                    play = Box.around(width - 44, top + 34, 28f)
                    val shown = if (width < 220) listOf("previous", "next") else commands
                    buttons = row(shown, 16f, top + if (wide) 138 else 134, (width - 32 - 2 * (shown.size - 1)) / shown.size)
                }
                text = Box(18f, top + 13 + alone, width - if (narrow) 14 else 86, height)
                line = lineAt(16f, width - 16, top + 80)
                times = Box(18f, top + 90, width - 18, top + 108)
                rowsArea = Box(8f, 0f, width - 8, height - 8)
                sizes = if (width >= 470) 24f to 15f else 21f to 14f
            }
        }
        this.picture = picture
        stage = if (form == Form.TALL) Box(0f, picture.bottom, width, height) else all
        this.rowsArea = rowsArea
        this.buttons = buttons
        this.group = group
        this.line = line
        this.times = times
        this.text = text
        this.play = play
        titleSize = sizes.first
        artistSize = sizes.second
    }

    private fun square(x: Float, y: Float) = Box.around(x, y, 22f)

    private fun lineAt(from: Float, to: Float, y: Float) = Box(from, y - 10, to, y + 10)

    private fun row(commands: List<String>, from: Float, y: Float, each: Float) = commands.mapIndexed { index, command ->
        val left = from + index * (each + 2)
        command to Box(left, y - 22, left + each, y + 22)
    }

    companion object {
        const val ROW_HEIGHT = 54f
        private val commands = listOf("shuffle", "previous", "next", "favorite")
    }
}
