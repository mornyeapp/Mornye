package com.zarz.mornye

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONObject

/** How covers are cut in notifications and widgets. */
internal enum class CoverShape {
    SHAPES, ROUNDED, CIRCLE;

    val id: String get() = name.lowercase()

    companion object {
        fun parse(id: String?): CoverShape? = entries.firstOrNull { it.id == id }
    }
}

/** What the person chose in Settings, Notifications and widgets (OutsideLook in Dart). */
internal data class OutsideLook(
    val shape: CoverShape = CoverShape.SHAPES,
    /** The progress takes the songs' colours, else the app's. */
    val coverColors: Boolean = true,
    /** What the status bar says: "songs", "percent" or "off". */
    val count: String = COUNT_SONGS,
    /** A finished run shows its covers as a picture. */
    val pictures: Boolean = true,
    val downloads: Boolean = true,
    /** The widgets take the Mornye look, else the Material one. */
    val mornye: Boolean = false,
    /** The app's accent, for a widget with nothing to play. */
    val accent: Int = ACCENT,
) {
    /** Whether the widgets look the same with [other]. */
    fun drawsLike(other: OutsideLook) = shape == other.shape && mornye == other.mornye && accent == other.accent

    companion object {
        private const val ACCENT = 0xff007aff.toInt()
        const val COUNT_SONGS = "songs"
        const val COUNT_PERCENT = "percent"
        const val COUNT_OFF = "off"

        private const val KEY = "look"

        fun preferences(context: Context): SharedPreferences =
            context.getSharedPreferences("outside_look", Context.MODE_PRIVATE)

        /** Keeps what Dart sends, and draws the widgets again when that changes them. */
        fun save(context: Context, values: Map<*, *>) {
            val before = read(context)
            preferences(context).edit().putString(KEY, JSONObject(values).toString()).apply()
            if (!read(context).drawsLike(before)) redrawWidgets(context)
        }

        fun redrawWidgets(context: Context) {
            if (PlayerWidgetProvider.installedCount(context) > 0) PlayerWidgetProvider.redraw(context)
            DownloadQueueWidgetProvider.redraw(context)
        }

        fun read(context: Context): OutsideLook =
            parse(preferences(context).getString(KEY, null))

        fun parse(text: String?): OutsideLook {
            val values = text?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return OutsideLook()
            return OutsideLook(
                shape = CoverShape.parse(values.optString("shape")) ?: CoverShape.SHAPES,
                coverColors = values.optBoolean("coverColors", true),
                count = values.optString("count", COUNT_SONGS),
                pictures = values.optBoolean("pictures", true),
                downloads = values.optBoolean("downloads", true),
                mornye = values.optString("style") == "mornye",
                accent = values.optLong("accent", ACCENT.toLong()).toInt(),
            )
        }
    }
}
