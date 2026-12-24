package com.zarz.mornye

import android.app.Activity
import android.app.HandoffActivityData
import android.app.HandoffActivityParams
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.os.PersistableBundle
import androidx.annotation.RequiresApi

/**
 * Android 17 offers the open app on the person's other devices. What moves is
 * the song and its position; the other device plays its own copy.
 */
internal object Handoff {
    const val EXTRA_TITLE = "com.zarz.mornye.extra.HANDOFF_TITLE"
    const val EXTRA_ARTIST = "com.zarz.mornye.extra.HANDOFF_ARTIST"
    const val EXTRA_POSITION = "com.zarz.mornye.extra.HANDOFF_POSITION"

    fun enable(activity: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.CINNAMON_BUN) return
        try {
            activity.setHandoffEnabled(true, HandoffActivityParams.Builder().build())
        } catch (error: Exception) {
            android.util.Log.w("Handoff", "Not available", error)
        }
    }

    @RequiresApi(Build.VERSION_CODES.CINNAMON_BUN)
    fun data(activity: Activity): HandoffActivityData {
        val builder = HandoffActivityData.Builder(ComponentName(activity, MornyeActivity::class.java))
        val state = PlayerWidgetBridge.latestState(activity)
        val title = state.optString("songTitle")
        if (title.isNotEmpty()) {
            val since = System.currentTimeMillis() - state.optLong("positionAt")
            builder.setExtras(
                PersistableBundle().apply {
                    putString(EXTRA_TITLE, title)
                    putString(EXTRA_ARTIST, state.optString("songArtist"))
                    putLong(
                        EXTRA_POSITION,
                        handoffPosition(
                            position = state.optLong("position"),
                            elapsed = since,
                            speed = state.optDouble("speed", 0.0),
                            duration = state.optLong("duration"),
                        ),
                    )
                },
            )
        }
        return builder.build()
    }

    /** The song another device sent, for `continue` in app_actions.dart. */
    fun request(intent: Intent): Map<String, Any?>? {
        val title = intent.getStringExtra(EXTRA_TITLE)?.takeIf(String::isNotBlank) ?: return null
        val request = mapOf(
            "title" to title,
            "artist" to intent.getStringExtra(EXTRA_ARTIST).orEmpty(),
            "position" to intent.getLongExtra(EXTRA_POSITION, 0),
        )
        intent.removeExtra(EXTRA_TITLE)
        return request
    }
}

/** Where a song is [elapsed] ms after it was at [position], in ms. */
internal fun handoffPosition(position: Long, elapsed: Long, speed: Double, duration: Long): Long {
    val now = position + (elapsed.coerceAtLeast(0) * speed).toLong()
    return if (duration > 0) now.coerceIn(0, duration) else now.coerceAtLeast(0)
}
