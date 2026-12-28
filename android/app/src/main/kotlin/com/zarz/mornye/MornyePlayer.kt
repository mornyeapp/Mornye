package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.widget.RemoteViews
import org.json.JSONObject

/** What the player widget says in the Mornye look: what plays, or else what was played last. */
internal object MornyePlayer {
    /** A song that follows or something played lately; [command] plays it. */
    class Entry(val title: String, val text: String, val cover: String, val kind: String, val command: String?)

    fun next(state: JSONObject): List<Entry> = entries(state, "next") {
        val at = it.optInt("at", -1)
        Entry(it.optString("title"), it.optString("artist"), it.optString("cover"), "song", if (at < 0) null else "queue:$at")
    }

    fun recent(state: JSONObject): List<Entry> = entries(state, "recent") {
        val id = it.optString("id")
        val command = if (id.isEmpty()) null else "recent:$id"
        Entry(it.optString("title"), it.optString("detail"), it.optString("cover"), it.optString("kind"), command)
    }

    private fun entries(state: JSONObject, key: String, entry: (JSONObject) -> Entry): List<Entry> {
        val list = state.optJSONArray(key) ?: return emptyList()
        return (0 until list.length()).mapNotNull { list.optJSONObject(it) }.map(entry)
    }

    /** [loaded] runs when a cover that was missing is there. */
    fun render(
        context: Context, state: JSONObject, cover: Bitmap?, style: PlayerWidgetStyle, width: Int, height: Int,
        owned: MutableList<Bitmap>?, loaded: (() -> Unit)?,
    ): RemoteViews {
        val active = state.optBoolean("canPlay")
        val recent = recent(state)
        val first = if (active) null else recent.firstOrNull()
        val others = if (active) recent else recent.drop(1)
        val follow = when {
            !style.next -> emptyList()
            active -> next(state)
            else -> others
        }
        val nothing = !active && first == null
        val text = when {
            active -> state.optString("artist")
            else -> first?.text ?: context.getString(R.string.player_widget_empty)
        }
        val seed = CoversWidget.seed(state, cover)
        val plan = MornyePlan(
            width.toFloat(), height.toFloat(), follow.size, recent = if (nothing) 0 else others.size + 1,
            artist = (style.artist || nothing) && text.isNotEmpty(), action = active || first?.command != null,
            mirrored = MornyeWidget.rtl(context),
        )
        val list = plan.form == MornyePlan.Form.LIST
        fun entry(from: Entry) = MornyeEntry(
            from.title, from.text, OutsideCovers.stored(context, from.cover) ?: OutsideCovers.get(context, from.cover, loaded),
            if (list) kind(context, from.kind) else "",
            from.command?.let { PlayerWidgetProvider.commandIntent(context, it) },
        )
        val playing = PlayerWidgetBridge.live && state.optBoolean("playing")
        val played = context.getString(R.string.player_widget_recently_played)
        val now = when {
            active -> {
                val label = when {
                    playing -> context.getString(R.string.player_widget_now_playing)
                    list && state.optBoolean("song") -> kind(context, "song")
                    else -> played
                }
                MornyeEntry(
                    state.optString("title"), text, CoverArt(cover, seed), label,
                    PlayerWidgetProvider.commandIntent(context, "toggle"),
                )
            }
            first != null -> entry(first).let {
                // The band below says it already.
                if (list || plan.rows.isNotEmpty()) it else MornyeEntry(it.title, it.text, it.cover, played, it.press)
            }
            else -> MornyeEntry(
                context.applicationInfo.loadLabel(context.packageManager).toString(), text, null, sentence = true,
            )
        }
        val button = now.press?.let {
            if (playing) {
                MornyeButton(R.drawable.ic_mornye_pause, context.getString(R.string.player_widget_pause), it)
            } else {
                MornyeButton(R.drawable.ic_mornye_play, context.getString(R.string.player_widget_play), it)
            }
        }
        val head = if (list || !active) played else context.getString(R.string.player_widget_next_songs)
        val rows = (if (list) others else follow).take(plan.rows.size).map(::entry)
        val colors = MornyeColors.of(context, style.theme, seed, idle = !active)
        return MornyeWidget.render(
            context, plan, MornyeCard(now, button, head, rows), colors, CoverShape.parse(style.shape), style.transparency, owned,
        ).apply {
            setOnClickPendingIntent(R.id.player_widget_root, PlayerWidgetProvider.launchIntent(context, "open"))
        }
    }

    /** Only the words, which change with every line of the lyrics. */
    fun light(context: Context, state: JSONObject): RemoteViews? {
        if (!state.optBoolean("canPlay")) return null
        val mirrored = MornyeWidget.rtl(context)
        return RemoteViews(context.packageName, R.layout.widget_mornye).apply {
            setTextViewText(R.id.player_widget_title, MornyeWidget.sided(state.optString("title"), mirrored))
            setTextViewText(R.id.player_widget_artist, MornyeWidget.sided(state.optString("artist"), mirrored))
        }
    }

    private fun kind(context: Context, kind: String): String = when (kind) {
        "album" -> context.getString(R.string.player_widget_album)
        "song" -> context.getString(R.string.player_widget_song)
        else -> ""
    }
}
