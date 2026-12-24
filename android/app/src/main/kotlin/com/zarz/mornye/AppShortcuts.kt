package com.zarz.mornye

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat

/** The menu shown when the app's icon is held, named in the app's language. */
internal object AppShortcuts {
    private const val PREFS = "app_shortcuts"

    private val icons = mapOf(
        "shuffle" to R.drawable.ic_shortcut_shuffle,
        "loved" to R.drawable.ic_shortcut_loved,
        "recognize" to R.drawable.ic_shortcut_recognize,
        "search" to R.drawable.ic_shortcut_search,
    )

    /** Stores the [titles] Dart sent, by action id, and shows them. */
    fun publish(context: Context, titles: Map<*, *>?) {
        val edit = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        for (id in AppActionBridge.ids) (titles?.get(id) as? String)?.let { edit.putString(id, it) }
        edit.apply()
        refresh(context)
    }

    /**
     * Ties the shortcuts to the launcher entry in use: Android drops those of
     * an entry that a change of the app icon turned off.
     */
    fun refresh(context: Context) {
        val titles = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val entry = context.packageManager.getLaunchIntentForPackage(context.packageName)?.component ?: return
        try {
            val shortcuts = AppActionBridge.ids.mapNotNull { id ->
                val title = titles.getString(id, null) ?: return@mapNotNull null
                ShortcutInfoCompat.Builder(context, id)
                    .setShortLabel(title)
                    .setIcon(IconCompat.createWithResource(context, icons.getValue(id)))
                    .setActivity(ComponentName(context.packageName, entry.className))
                    .setIntent(appActionIntent(context, id))
                    .build()
            }.take(ShortcutManagerCompat.getMaxShortcutCountPerActivity(context))
            if (shortcuts.isNotEmpty()) ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts)
        } catch (error: Exception) {
            // A launcher change can lock the shortcut service for a moment.
            android.util.Log.w("AppShortcuts", "Could not publish shortcuts", error)
        }
    }
}

/** Opens the app and runs the action [id] there. */
internal fun appActionIntent(context: Context, id: String): Intent =
    Intent("com.zarz.mornye.action.APP_ACTION")
        .setClass(context, MornyeActivity::class.java)
        .putExtra(AppActionBridge.EXTRA_ACTION, id)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

/** Quick Settings: opens the page that listens and names the song. */
class RecognizeTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        // A button, not a switch: it never looks turned on.
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun(::open) else open()
    }

    private fun open() {
        val intent = appActionIntent(this, "recognize")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this,
                    1,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(intent)
        }
    }
}
