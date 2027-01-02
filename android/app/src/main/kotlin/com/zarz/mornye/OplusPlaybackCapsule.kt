package com.zarz.mornye

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.support.v4.media.MediaMetadataCompat
import android.util.Log
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioServicePlugin

internal const val EXTRA_MORNYE_LYRIC_LINE = "mornye_lyric_line"
internal const val EXTRA_MORNYE_ORIGINAL_TITLE = "mornye_original_title"
internal const val EXTRA_MORNYE_ORIGINAL_ARTIST = "mornye_original_artist"

internal data class PlaybackCapsuleContent(
    val capsuleText: String,
    val cardTitle: String,
    val cardSubtitle: String?,
    val cardSubText: String?,
    val isLyric: Boolean,
)

/**
 * Resolves the capsule and expanded card text for the current track or synced lyric line.
 * When [lyricLine] is active, the real song title and artist remain visible in the expanded card.
 */
internal fun resolvePlaybackCapsuleContent(
    title: String?,
    artist: String?,
    album: String?,
    displayTitle: String?,
    displaySubtitle: String?,
    lyricLine: String?,
    originalTitle: String?,
    originalArtist: String?,
): PlaybackCapsuleContent? {
    val cleanLyric = lyricLine?.trim()?.takeIf(String::isNotEmpty)
    if (cleanLyric != null) {
        val songInfo = listOfNotNull(
            originalTitle?.trim()?.takeIf(String::isNotEmpty)
                ?: title?.trim()?.takeIf(String::isNotEmpty),
            originalArtist?.trim()?.takeIf(String::isNotEmpty)
                ?: artist?.trim()?.takeIf(String::isNotEmpty),
        ).joinToString(" · ").takeIf(String::isNotEmpty)
        return PlaybackCapsuleContent(
            capsuleText = cleanLyric,
            cardTitle = cleanLyric,
            cardSubtitle = songInfo,
            cardSubText = null,
            isLyric = true,
        )
    }

    val resolvedTitle = displayTitle?.trim()?.takeIf(String::isNotEmpty)
        ?: title?.trim()?.takeIf(String::isNotEmpty)
        ?: return null
    val resolvedArtist = displaySubtitle?.trim()?.takeIf(String::isNotEmpty)
        ?: artist?.trim()?.takeIf(String::isNotEmpty)
    val resolvedAlbum = album?.trim()?.takeIf {
        it.isNotEmpty() && it != resolvedTitle && it != resolvedArtist
    }
    return PlaybackCapsuleContent(
        capsuleText = resolvedTitle,
        cardTitle = resolvedTitle,
        cardSubtitle = resolvedArtist,
        cardSubText = resolvedAlbum,
        isLyric = false,
    )
}

/**
 * Posts a dedicated silent promoted notification for Oppo / OnePlus / realme (ColorOS / OxygenOS)
 * Live Capsules while audio is actively playing, leaving `AudioService`'s `MediaStyle` card untouched.
 */
internal object OplusPlaybackCapsule : AudioServicePlugin.PlaybackCapsuleObserver {
    internal const val CHANNEL_ID = "playback_live_capsule"
    internal const val NOTIFICATION_ID = 0x4D500001
    private const val LYRIC_MIN_INTERVAL_MS = 400L
    private const val TAG = "OplusPlaybackCapsule"

    private data class Signature(
        val mediaId: String?,
        val content: PlaybackCapsuleContent,
        val artIdentity: Int,
        val artWidth: Int,
        val artHeight: Int,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private var channelCreated = false
    private var shown = false
    private var lastPostedAt = 0L
    private var lastSignature: Signature? = null
    private var cachedArtIdentity = 0
    private var cachedArtWidth = 0
    private var cachedArtHeight = 0
    private var cachedArtCopy: Bitmap? = null
    private var pendingPost: Runnable? = null

    override fun onPlaybackChanged(
        context: Context,
        playing: Boolean,
        active: Boolean,
        metadata: MediaMetadataCompat?,
        artBitmap: Bitmap?,
        contentIntent: PendingIntent?,
        previousIntent: PendingIntent?,
        playPauseIntent: PendingIntent?,
        nextIntent: PendingIntent?,
    ) {
        if (!isOplusDevice() || Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return
        val app = context.applicationContext
        if (!playing || !active || metadata == null || !canPostPromotedLiveCapsule(app)) {
            cancel(app)
            return
        }
        val content = resolvePlaybackCapsuleContent(
            title = metadata.getString(MediaMetadataCompat.METADATA_KEY_TITLE),
            artist = metadata.getString(MediaMetadataCompat.METADATA_KEY_ARTIST),
            album = metadata.getString(MediaMetadataCompat.METADATA_KEY_ALBUM),
            displayTitle = metadata.getString(MediaMetadataCompat.METADATA_KEY_DISPLAY_TITLE),
            displaySubtitle = metadata.getString(MediaMetadataCompat.METADATA_KEY_DISPLAY_SUBTITLE),
            lyricLine = metadata.getString(EXTRA_MORNYE_LYRIC_LINE),
            originalTitle = metadata.getString(EXTRA_MORNYE_ORIGINAL_TITLE),
            originalArtist = metadata.getString(EXTRA_MORNYE_ORIGINAL_ARTIST),
        ) ?: run {
            cancel(app)
            return
        }

        val safeArt = copyArtIfNeeded(artBitmap)
        val mediaId = metadata.getString(MediaMetadataCompat.METADATA_KEY_MEDIA_ID)
        val signature = Signature(
            mediaId = mediaId,
            content = content,
            artIdentity = cachedArtIdentity,
            artWidth = cachedArtWidth,
            artHeight = cachedArtHeight,
        )
        if (shown && signature == lastSignature) return

        val sameTrack = lastSignature?.mediaId == mediaId
        val throttle = shown &&
            content.isLyric &&
            lastSignature?.content?.isLyric == true &&
            sameTrack
        val postNow = Runnable {
            pendingPost = null
            postNotification(
                context = app,
                content = content,
                signature = signature,
                art = safeArt,
                contentIntent = contentIntent,
                previousIntent = previousIntent,
                playPauseIntent = playPauseIntent,
                nextIntent = nextIntent,
            )
        }
        pendingPost?.let(mainHandler::removeCallbacks)
        pendingPost = null
        if (throttle) {
            val elapsed = SystemClock.uptimeMillis() - lastPostedAt
            if (elapsed < LYRIC_MIN_INTERVAL_MS) {
                pendingPost = postNow
                mainHandler.postDelayed(postNow, LYRIC_MIN_INTERVAL_MS - elapsed)
                return
            }
        }
        postNow.run()
    }

    override fun onPlaybackStopped(context: Context) {
        if (!isOplusDevice() || Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return
        cancel(context.applicationContext)
    }

    private fun copyArtIfNeeded(artBitmap: Bitmap?): Bitmap? {
        if (artBitmap == null || artBitmap.isRecycled) {
            cachedArtIdentity = 0
            cachedArtWidth = 0
            cachedArtHeight = 0
            cachedArtCopy = null
            return null
        }
        val identity = System.identityHashCode(artBitmap)
        val width = artBitmap.width
        val height = artBitmap.height
        val existing = cachedArtCopy
        if (existing != null &&
            !existing.isRecycled &&
            identity == cachedArtIdentity &&
            width == cachedArtWidth &&
            height == cachedArtHeight
        ) {
            return existing
        }
        val copied = runCatching { scaleCapsuleBitmap(artBitmap) }.getOrNull()
        cachedArtIdentity = if (copied != null) identity else 0
        cachedArtWidth = if (copied != null) width else 0
        cachedArtHeight = if (copied != null) height else 0
        cachedArtCopy = copied
        return copied
    }

    private fun ensureChannel(context: Context) {
        if (channelCreated || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                context.getString(R.string.playback_capsule_channel_name),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = context.getString(R.string.playback_capsule_channel_description)
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        channelCreated = true
    }

    private fun postNotification(
        context: Context,
        content: PlaybackCapsuleContent,
        signature: Signature,
        art: Bitmap?,
        contentIntent: PendingIntent?,
        previousIntent: PendingIntent?,
        playPauseIntent: PendingIntent?,
        nextIntent: PendingIntent?,
    ) {
        ensureChannel(context)
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val builder = OutsideNotices.builder(context, CHANNEL_ID)
            .setContentTitle(content.cardTitle)
            .setContentText(content.cardSubtitle)
            .setSubText(content.cardSubText)
            .setLargeIcon(art)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setRequestPromotedOngoing(true)
            .setShortCriticalText(trimCapsuleText(content.capsuleText, maxWidth = 12))
        if (contentIntent != null) {
            builder.setContentIntent(contentIntent)
        }

        val actions = buildList {
            previousIntent?.let {
                add(OplusCapsuleAction(context.getString(R.string.playback_capsule_previous), it))
            }
            playPauseIntent?.let {
                add(OplusCapsuleAction(context.getString(R.string.playback_capsule_pause), it))
            }
            nextIntent?.let {
                add(OplusCapsuleAction(context.getString(R.string.playback_capsule_next), it))
            }
        }
        actions.forEach { action ->
            builder.addAction(0, action.label, action.pendingIntent)
        }

        if (Build.VERSION.SDK_INT >= OPLUS_CUSTOM_TEMPLATE_MIN_SDK) {
            val split = splitCapsuleText(content.capsuleText, leftMaxWidth = 10, rightMaxWidth = 12)
            val icon = art?.let(Icon::createWithBitmap)
                ?: Icon.createWithResource(context, R.drawable.ic_notification_mornye)
            builder.attachOplusLiveAlertTemplate(
                icon = icon,
                iconExtraKey = "mornye_playback_capsule_icon",
                leftText = split.left.ifEmpty { null },
                rightText = split.right.ifEmpty { null },
                title = content.cardTitle,
                lines = listOfNotNull(content.cardSubtitle, content.cardSubText),
                criticalContent = content.cardSubtitle ?: content.cardTitle,
                actions = actions,
                actionPiPrefix = "mornye_playback_capsule_action_",
                isOplus = true,
            )
        }

        try {
            manager.notify(NOTIFICATION_ID, builder.build())
            shown = true
            lastPostedAt = SystemClock.uptimeMillis()
            lastSignature = signature
        } catch (error: SecurityException) {
            Log.w(TAG, "Playback live capsule permission denied: ${error.message}")
            shown = false
            lastSignature = null
        }
    }

    private fun cancel(context: Context) {
        pendingPost?.let(mainHandler::removeCallbacks)
        pendingPost = null
        lastSignature = null
        cachedArtIdentity = 0
        cachedArtWidth = 0
        cachedArtHeight = 0
        cachedArtCopy = null
        if (!shown) return
        shown = false
        runCatching {
            context.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        }
    }
}
