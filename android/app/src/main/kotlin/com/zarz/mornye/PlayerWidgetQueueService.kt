package com.zarz.mornye

import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONObject

/** Supplies the current playback queue to each scrollable home-screen widget. */
class PlayerWidgetQueueService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = QueueFactory(
        applicationContext,
    )

    private class QueueFactory(
        private val context: android.content.Context,
    ) : RemoteViewsFactory {
        private var items: List<JSONObject> = emptyList()

        override fun onCreate() = loadItems()
        override fun onDataSetChanged() = loadItems()
        override fun onDestroy() { items = emptyList() }
        override fun getCount() = items.size
        override fun getViewAt(position: Int): RemoteViews? {
            val item = items.getOrNull(position) ?: return null
            return RemoteViews(context.packageName, R.layout.widget_player_queue_row).apply {
                setTextViewText(R.id.player_widget_queue_title, item.optString("title").ifEmpty { context.getString(R.string.player_widget_name) })
                setTextViewText(R.id.player_widget_queue_artist, item.optString("artist"))
                setOnClickFillInIntent(R.id.player_widget_queue_row, Intent()
                    .putExtra(PlayerWidgetProvider.COMMAND, "queue_item")
                    .putExtra(PlayerWidgetProvider.QUEUE_INDEX, position))
            }
        }

        override fun getLoadingView(): RemoteViews? = null
        override fun getViewTypeCount() = 1
        override fun getItemId(position: Int) = position.toLong()
        override fun hasStableIds() = false

        private fun loadItems() {
            val queue = PlayerWidgetProvider.state(context).optJSONArray("queue")
            items = if (queue == null) emptyList() else (0 until queue.length()).mapNotNull { index ->
                queue.optJSONObject(index)
            }
        }
    }
}
