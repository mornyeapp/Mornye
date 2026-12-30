package com.zarz.mornye

import android.content.Context
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.util.LinkedHashMap
import java.util.UUID
import xyz.luan.audioplayers.OpenSongs

/**
 * Short-lived descriptor leases for zero-copy SAF playback. The returned proc
 * path identifies the lease. The Android audio plugin must duplicate this
 * descriptor, never reopen it (AppFuse rejects reopening). A small hard cap
 * protects against abandoned method calls.
 *
 * The leases belong to the process, not an Activity: playback a media browser
 * starts without one opens them through the engine channel, the Activity
 * channel that replaces it closes them, and playback outlives the Activity.
 */
internal object SafPlaybackLeases {
    private class Lease(val descriptor: ParcelFileDescriptor, val document: String)

    private val lock = Any()
    private val leases = LinkedHashMap<String, Lease>()

    init {
        OpenSongs.keyOf = ::documentOf
    }

    fun open(context: Context, uriStr: String): Map<String, String>? {
        if (!uriStr.startsWith("content://")) return null
        val descriptor = try {
            context.openSafAudioDescriptor(Uri.parse(uriStr))
        } catch (e: Exception) {
            android.util.Log.w("Mornye", "Failed to open SAF playback descriptor: ${e.message}")
            null
        } ?: return null

        if (!isSeekableSafDescriptor(descriptor)) {
            descriptor.close()
            return null
        }
        val token = UUID.randomUUID().toString()
        synchronized(lock) {
            while (leases.size >= 4) {
                val oldest = leases.entries.firstOrNull() ?: break
                leases.remove(oldest.key)
                try {
                    oldest.value.descriptor.close()
                } catch (_: Exception) {}
            }
            leases[token] = Lease(descriptor, safDocumentKey(Uri.parse(uriStr)))
        }
        return mapOf(
            "token" to token,
            "path" to "/proc/self/fd/${descriptor.fd}",
            "display_name" to context.buildUriDisplayName(Uri.parse(uriStr)),
        )
    }

    /** The [safDocumentKey] of the document leased as descriptor [fd]. */
    fun documentOf(fd: Int): String? = synchronized(lock) {
        leases.values.firstOrNull { it.descriptor.fd == fd }?.document
    }

    fun close(token: String) {
        if (token.isBlank()) return
        val lease = synchronized(lock) {
            leases.remove(token)
        } ?: return
        try {
            lease.descriptor.close()
        } catch (_: Exception) {}
    }
}
