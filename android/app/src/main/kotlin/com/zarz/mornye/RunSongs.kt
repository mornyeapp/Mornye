package com.zarz.mornye

import android.content.Context
import android.graphics.Canvas
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min

/** Where a song of a run stands. */
internal enum class RunSongState {
    DONE, FAILED, NOW, WAITING;

    companion object {
        fun parse(id: String): RunSongState = entries.firstOrNull { it.name.equals(id, ignoreCase = true) } ?: WAITING
    }
}

internal data class RunSong(
    val title: String,
    val artist: String,
    val cover: String,
    val state: RunSongState,
    val album: String = "",
)

/**
 * The songs around the one coming in, in the run's order. A run of up to
 * [WHOLE] songs is always here in full.
 */
internal data class RunSongs(val songs: List<RunSong> = emptyList()) {
    val now: RunSong? get() = songs.firstOrNull { it.state == RunSongState.NOW }

    /** What came in, the latest first. */
    val done: List<RunSong> get() = songs.filter { it.state == RunSongState.DONE }.asReversed()
    val waiting: List<RunSong> get() = songs.filter { it.state == RunSongState.WAITING }

    /** The album, when every song here is of the same one and shares its cover. */
    val album: RunSong?
        get() = songs.firstOrNull()?.takeIf { first ->
            songs.size > 1 && first.cover.isNotEmpty() && songs.all { it.cover == first.cover && it.album == first.album }
        }

    fun toJson(): String = JSONArray().also { list ->
        for (song in songs) {
            list.put(
                JSONObject().put("title", song.title).put("artist", song.artist).put("cover", song.cover)
                    .put("album", song.album).put("state", song.state.name.lowercase()),
            )
        }
    }.toString()

    companion object {
        const val WHOLE = 9
        private const val WAITING = 8

        /** Keeps the last [WHOLE] that came to an end and the next [WAITING] of [all]. */
        fun around(all: List<RunSong>): RunSongs {
            val ended = all.count { it.state == RunSongState.DONE || it.state == RunSongState.FAILED }
            var skip = ended - WHOLE
            var room = WAITING
            return RunSongs(all.filter { song ->
                when (song.state) {
                    RunSongState.DONE, RunSongState.FAILED -> skip-- <= 0
                    RunSongState.NOW -> true
                    RunSongState.WAITING -> room-- > 0
                }
            })
        }

        /** From the maps Dart sends, their keys as in [toJson]. */
        fun of(songs: List<*>): RunSongs = RunSongs(songs.filterIsInstance<Map<*, *>>().map { song ->
            fun text(key: String) = song[key]?.toString().orEmpty()
            RunSong(text("title"), text("artist"), text("cover"), RunSongState.parse(text("state")), text("album"))
        })

        fun parse(text: String?): RunSongs {
            val list = text?.let { runCatching { JSONArray(it) }.getOrNull() } ?: return RunSongs()
            return RunSongs((0 until list.length()).mapNotNull { list.optJSONObject(it) }.map {
                RunSong(
                    it.optString("title"), it.optString("artist"), it.optString("cover"),
                    RunSongState.parse(it.optString("state")), it.optString("album"),
                )
            })
        }
    }
}

/**
 * The songs of the queue the service runs, which stay here when the queue's
 * own items have been handed over. Callers hold the queue's lock.
 */
internal class NativeRunSongs {
    private val songs = LinkedHashMap<String, RunSong>()
    private var key = 0
    private var current = ""
    private var around: RunSongs? = null

    fun reset(requests: List<DownloadService.NativeDownloadRequest>) {
        songs.clear()
        add(requests)
    }

    fun add(requests: List<DownloadService.NativeDownloadRequest>) {
        around = null
        for (it in requests) {
            songs[it.itemId] = RunSong(it.trackName, it.artistName, it.coverUrl, RunSongState.WAITING, it.albumName)
        }
    }

    /** The songs around [currentId]; the same object while nothing changes. */
    fun around(currentId: String, statusOf: (String) -> String?): RunSongs {
        fun state(id: String) = when (statusOf(id)) {
            "completed" -> RunSongState.DONE
            "failed", "skipped" -> RunSongState.FAILED
            else -> if (id == currentId) RunSongState.NOW else RunSongState.WAITING
        }
        val nextKey = songs.keys.fold(0) { sum, id -> sum * 31 + state(id).ordinal }
        around?.let { if (key == nextKey && current == currentId) return it }
        key = nextKey
        current = currentId
        return RunSongs.around(songs.map { (id, song) -> song.copy(state = state(id)) }).also { around = it }
    }

    /** What came in and what failed; what the person took out is in neither. */
    fun ended(statusOf: (String) -> String?): Pair<List<RunSong>, List<RunSong>> {
        val done = ArrayList<RunSong>()
        val failed = ArrayList<RunSong>()
        for ((id, song) in songs) {
            when (statusOf(id)) {
                "completed" -> done += song.copy(state = RunSongState.DONE)
                "failed" -> failed += song.copy(state = RunSongState.FAILED)
            }
        }
        return done to failed
    }
}

/**
 * How long a run still takes, from how fast it went since it last started.
 * It says nothing before there is enough to go by.
 */
internal class RunClock {
    private var startedAt = 0L
    private var from = -1f
    private var last = 0f
    private var toldAt = 0L
    private var told: Long? = null

    fun reset() {
        from = -1f
        told = null
    }

    /** Milliseconds left with [part] of the run finished at [now], or null. A new guess comes once a second. */
    fun left(part: Float, now: Long): Long? {
        if (part < 0) return null
        // Fewer done than a moment ago: another run, or more songs in this one.
        val anew = from < 0 || part < last - 0.01f
        last = part
        if (anew) {
            from = part
            startedAt = now
            toldAt = now
            told = null
            return null
        }
        if (now - toldAt < 1_000) return told
        toldAt = now
        val elapsed = now - startedAt
        val moved = part - from
        told = if (elapsed < 5_000 || moved < 0.02f || part >= 1f) null else (elapsed * ((1f - part) / moved)).toLong()
        return told
    }
}

/**
 * A run as a row in dp: what came in on the left, the song coming in large,
 * what waits on the right. An album's songs share one cover, so they show
 * their numbers instead.
 */
internal fun drawRunRow(
    context: Context, canvas: Canvas, songs: RunSongs, run: RunProgress, part: Float, shape: CoverShape, tones: Tones,
    from: Float, to: Float, y: Float, big: Float, small: Float, cover: (String) -> CoverArt?,
) {
    val middle = from + big + (to - from - 2 * big) * part.coerceIn(0f, 1f)
    val gap = big * 0.13f + 2
    val album = songs.album != null
    val left = if (album) run.done else songs.done.size
    val right = if (album) run.total - run.done - 1 else songs.waiting.size
    for (side in intArrayOf(-1, 1)) {
        val room = if (side < 0) middle - big - gap - from else to - middle - big - gap
        val count = if (side < 0) left else right
        val fits = if (room >= small * 0.8f) max(1, ((room + gap) / (small * 1.5f + gap)).toInt()) else 0
        val shown = min(count, fits)
        if (shown <= 0) continue
        val radius = min(small, (room - gap * (shown - 1)) / (2 * shown))
        var x = middle + side * (big + gap + radius)
        for (i in 0 until shown) {
            val soft = SoftShape.others[i % SoftShape.others.size]
            val outline = shape.path(soft, x, y, radius)
            val alpha = if (side < 0) 255 else max(90, 185 - i * 30)
            if (!album) {
                val song = if (side < 0) songs.done[i] else songs.waiting[i]
                OutsideArt.cover(context, canvas, cover(song.cover), outline, x, y, radius, alpha)
            } else if (side < 0) {
                canvas.drawPath(outline, OutsideArt.fill(tones.accent))
                OutsideArt.icon(context, canvas, R.drawable.ic_widget_done, x, y, radius * 1.05f, tones.onAccent)
            } else {
                canvas.drawPath(outline, OutsideArt.fill(tones.on).apply { this.alpha = 38 })
                OutsideArt.words(context, canvas, "${run.done + 2 + i}", x, y, radius * 0.86f, tones.on, alpha)
            }
            x += side * (2 * radius + gap)
        }
    }
    val now = songs.now?.cover ?: songs.album?.cover.orEmpty()
    OutsideArt.cover(context, canvas, cover(now), shape.path(SoftShape.COOKIE9, middle, y, big), middle, y, big)
}
