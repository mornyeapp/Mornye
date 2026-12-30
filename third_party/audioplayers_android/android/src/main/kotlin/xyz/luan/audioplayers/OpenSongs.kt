package xyz.luan.audioplayers

import java.io.FileDescriptor
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** The songs played from descriptors of the app, so that the app can rewrite their files. */
object OpenSongs {
    /** Set by the app: names the file behind descriptor `n` of a `/proc/self/fd/n` source. */
    @Volatile
    var keyOf: (Int) -> String? = { null }

    internal val plugins = CopyOnWriteArraySet<AudioplayersPlugin>()

    fun isOpen(key: String): Boolean = plugins.any { it.reads(key) }

    /**
     * The players of the song [key] go on with [copy], a read-only descriptor of the same bytes.
     * Waits for them, so never call it from the playback thread.
     */
    fun continueWith(key: String, copy: FileDescriptor) {
        val reading = plugins.toList()
        val left = CountDownLatch(reading.size)
        reading.forEach { it.continueWith(key, copy, left::countDown) }
        left.await(5, TimeUnit.SECONDS)
    }
}
