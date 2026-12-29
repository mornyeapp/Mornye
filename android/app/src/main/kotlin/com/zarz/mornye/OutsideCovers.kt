package com.zarz.mornye

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.SystemClock
import android.util.LruCache
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

/** A cover as the notifications and widgets draw it; [picture] is null when there is none. */
internal class CoverArt(val picture: Bitmap?, val seed: Int)

/**
 * Small copies of covers for what the app shows outside itself. They are
 * kept on disk too: a widget draws again long after the app has closed.
 */
internal object OutsideCovers {
    /** The side of a copy in pixels, enough for a cover of 100 dp on most phones. */
    private const val SIDE = 288
    private const val MAX_BYTES = 12 * 1024 * 1024
    private const val KEPT_FILES = 80
    private const val RETRY_AFTER_MS = 60_000L

    private val memory = LruCache<String, CoverArt>(24)
    private val waiting = HashMap<String, MutableList<() -> Unit>>()
    private val failed = HashMap<String, Long>()
    private val loader = Executors.newFixedThreadPool(2) { task ->
        Thread(task, "mornye-outside-covers").apply { isDaemon = true; priority = Thread.MIN_PRIORITY }
    }

    /**
     * The cover at [source] when it is at hand. Otherwise null, and [loaded]
     * runs on a loader thread once it is there.
     */
    fun get(context: Context, source: String, loaded: (() -> Unit)? = null): CoverArt? {
        if (source.isEmpty()) return null
        memory.get(source)?.let { return it }
        val app = context.applicationContext
        synchronized(waiting) {
            if (loaded == null) return null
            waiting[source]?.let { it += loaded; return null }
            val last = failed[source]
            if (last != null && SystemClock.elapsedRealtime() - last < RETRY_AFTER_MS) return null
            waiting[source] = mutableListOf(loaded)
        }
        loader.execute {
            val cover = runCatching { load(app, source) }.getOrNull()
            val callbacks = synchronized(waiting) {
                if (cover == null) failed[source] = SystemClock.elapsedRealtime() else failed.remove(source)
                waiting.remove(source).orEmpty()
            }
            if (cover != null) callbacks.distinct().forEach { runCatching(it) }
        }
        return null
    }

    /** The cover at [source] without the network, for a thread that may read files. */
    fun stored(context: Context, source: String): CoverArt? {
        if (source.isEmpty()) return null
        memory.get(source)?.let { return it }
        val file = file(context, source)
        if (!file.isFile) return null
        return BitmapFactory.decodeFile(file.path)?.let { remember(source, it) }
    }

    private fun load(context: Context, source: String): CoverArt? {
        stored(context, source)?.let { return it }
        val bytes = read(context, source) ?: return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val shorter = minOf(bounds.outWidth, bounds.outHeight)
        if (shorter <= 0) return null
        val options = BitmapFactory.Options().apply { inSampleSize = sample(shorter) }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        val picture = square(decoded)
        runCatching {
            val file = file(context, source)
            file.parentFile?.mkdirs()
            val part = File(file.path + ".part")
            part.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 90, it) }
            part.renameTo(file)
            trim(file.parentFile)
        }
        return remember(source, picture)
    }

    /** The largest power of two that leaves at least [SIDE] pixels. */
    internal fun sample(shorter: Int): Int {
        var sample = 1
        while (shorter / (sample * 2) >= SIDE) sample *= 2
        return sample
    }

    private fun square(source: Bitmap): Bitmap {
        val side = minOf(source.width, source.height)
        val cut = Bitmap.createBitmap(source, (source.width - side) / 2, (source.height - side) / 2, side, side)
        return if (side > SIDE) Bitmap.createScaledBitmap(cut, SIDE, SIDE, true) else cut
    }

    private fun remember(source: String, picture: Bitmap) =
        CoverArt(picture, OutsideArt.seed(picture)).also { memory.put(source, it) }

    private fun read(context: Context, source: String): ByteArray? {
        val uri = Uri.parse(source)
        return when (uri.scheme) {
            "http", "https" -> {
                val connection = URL(source).openConnection() as HttpURLConnection
                connection.connectTimeout = 10_000
                connection.readTimeout = 10_000
                try {
                    if (connection.responseCode != HttpURLConnection.HTTP_OK) null else connection.inputStream.use(::limited)
                } finally {
                    connection.disconnect()
                }
            }
            "content" -> context.contentResolver.openInputStream(uri)?.use(::limited)
            "file", null -> File(uri.path ?: return null).takeIf { it.isFile }?.inputStream()?.use(::limited)
            else -> null
        }
    }

    private fun limited(input: java.io.InputStream): ByteArray? {
        val result = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(16 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) return result.toByteArray()
            if (result.size() + count > MAX_BYTES) return null
            result.write(buffer, 0, count)
        }
    }

    private fun file(context: Context, source: String): File {
        val name = MessageDigest.getInstance("SHA-1").digest(source.toByteArray()).joinToString("") { "%02x".format(it) }
        return File(File(context.cacheDir, "outside_covers"), "$name.jpg")
    }

    private fun trim(folder: File?) {
        val files = folder?.listFiles() ?: return
        if (files.size <= KEPT_FILES) return
        files.sortedBy { it.lastModified() }.take(files.size - KEPT_FILES).forEach { it.delete() }
    }
}
