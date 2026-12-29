package com.zarz.mornye

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Notices that something has happened: those Dart asks for
 * (lib/services/outside/notice.dart) and the app's own native ones.
 */
internal object OutsideNotices {
    private const val COVER_REFRESH_MS = 250L
    private val main = Handler(Looper.getMainLooper())

    /** What Dart asks for (OutsideBridge there), also while no page is open. */
    fun attach(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.zarz.mornye/outside").setMethodCallHandler { call, result ->
            val values = call.arguments as? Map<*, *>
            when (call.method) {
                "look" -> OutsideLook.save(app, values.orEmpty())
                "show" -> show(app, values.orEmpty())
                "downloadsDone" -> {
                    fun songs(key: String) = RunSongs.of((values?.get(key) as? List<*>).orEmpty()).songs
                    DownloadNotices.showDone(app, songs("done"), songs("lost"))
                }
                "downloadsCleared" -> DownloadQueueWidgetProvider.push(app, null)
                "versionCheck" -> VersionNotice.configure(app, values)
                "versionTold" -> VersionNotice.told(app, call.arguments.toString())
                "skippedVersion" -> return@setMethodCallHandler result.success(VersionNotice.skipped(app))
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    /** The look every notification of the app starts from. */
    fun builder(context: Context, channel: String): NotificationCompat.Builder = NotificationCompat.Builder(context, channel)
        .setSmallIcon(R.drawable.ic_notification_mornye)
        .setColor(OutsideArt.BRAND)

    /**
     * Posts what [build] makes with the covers at hand, and once more when the
     * others have loaded, unless it is gone by then.
     */
    fun post(context: Context, id: Int, build: (Context, (String) -> CoverArt?) -> NotificationCompat.Builder) {
        val app = context.applicationContext
        val manager = app.getSystemService(NotificationManager::class.java)
        lateinit var again: Runnable
        val cover = { source: String ->
            OutsideCovers.get(app, source) {
                main.removeCallbacks(again)
                main.postDelayed(again, COVER_REFRESH_MS)
            }
        }
        again = Runnable {
            if (manager.activeNotifications.none { it.id == id && it.tag == null }) return@Runnable
            send(manager, id, build(app, cover).setOnlyAlertOnce(true))
        }
        send(manager, id, build(app, cover))
    }

    private fun send(manager: NotificationManager, id: Int, builder: NotificationCompat.Builder) {
        try {
            manager.notify(id, builder.build())
        } catch (error: SecurityException) {
            Log.w("OutsideNotices", "Notification permission denied: ${error.message}")
        }
    }

    private class Channel(val name: String, val about: String, val importance: Int)

    private val channels = mapOf(
        "library_scan" to Channel("Library Scan", "Shows local library scan progress", NotificationManager.IMPORTANCE_LOW),
        "library_actions" to
            Channel("Library actions", "Progress and results for groups of songs", NotificationManager.IMPORTANCE_DEFAULT),
        "new_episodes" to
            Channel("New Episodes", "Tells when a followed show has a new episode", NotificationManager.IMPORTANCE_DEFAULT),
        "app_updates" to
            Channel("New versions", "Tells when a new version of the app is out", NotificationManager.IMPORTANCE_DEFAULT),
    )

    fun ensureChannel(context: Context, id: String) {
        val channel = channels[id] ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(id, channel.name, channel.importance).apply {
                description = channel.about
                setSound(null, null)
                enableVibration(false)
            },
        )
    }

    /** Shows the notice Dart describes in [values], a Notice there. */
    fun show(context: Context, values: Map<*, *>) {
        fun text(key: String) = values[key]?.toString().orEmpty()
        fun texts(key: String) = (values[key] as? List<*>)?.map { it.toString() }.orEmpty()
        val id = (values["id"] as? Number)?.toInt() ?: return
        val channel = text("channel")
        val link = text("link")
        val covers = texts("covers")
        val lines = texts("lines")
        val mark = text("mark")
        // Shows and books keep the square their covers are made for.
        val soft = if (values["square"] == true) SoftShape.SQUARE else null
        ensureChannel(context, channel)
        post(context, id) { app, cover ->
            val look = OutsideLook.read(app)
            val large = when {
                covers.size > 1 -> NoticePictures.pile(app, covers.take(3).map(cover), look.shape, soft)
                covers.size == 1 -> NoticePictures.cover(app, cover(covers.first()), look.shape, soft = soft ?: SoftShape.COOKIE9)
                mark.startsWith(VERSION) -> NoticePictures.version(app, mark.removePrefix(VERSION), look.shape)
                else -> NoticePictures.mark(app, markIcon(mark), look.shape)
            }
            val notice = builder(app, channel)
                .setContentTitle(text("title"))
                .setContentText(text("text"))
                .setSubText(text("header").ifEmpty { null })
                .setLargeIcon(large)
                .setContentIntent(app.noticeIntent(link))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setCategory(NotificationCompat.CATEGORY_STATUS)
            when {
                lines.isNotEmpty() ->
                    notice.setStyle(NotificationCompat.InboxStyle().also { lines.forEach(it::addLine) })
                values["picture"] == true && look.pictures && covers.isNotEmpty() -> notice.setStyle(
                    NotificationCompat.BigPictureStyle()
                        .bigPicture(
                            if (covers.size > 1) NoticePictures.poster(app, covers.take(10).map(cover), emptyList(), look)
                            else NoticePictures.disc(app, cover(covers.first()), look),
                        )
                        .bigLargeIcon(null as Bitmap?)
                        .setSummaryText(text("text")),
                )
                else -> notice.setStyle(NotificationCompat.BigTextStyle().bigText(text("text")))
            }
            for (button in (values["buttons"] as? List<*>).orEmpty().filterIsInstance<Map<*, *>>()) {
                val name = button["id"].toString()
                notice.addAction(
                    0, button["title"].toString(),
                    if (button["opens"] == false) app.noticeButtonIntent(id, link, name) else app.noticeIntent(link, name),
                )
            }
            notice
        }
    }

    /** What Dart puts before a version's number in `mark`. */
    const val VERSION = "version:"

    private fun markIcon(name: String): Int = when (name) {
        "folder" -> R.drawable.ic_notification_folder
        "laptop" -> R.drawable.ic_notification_laptop
        "phone" -> R.drawable.ic_notification_phone
        "music" -> R.drawable.ic_widget_music
        "done" -> R.drawable.ic_widget_done
        "pause" -> R.drawable.ic_widget_pause
        else -> R.drawable.ic_notification_mornye
    }
}
