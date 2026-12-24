package com.zarz.mornye

import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.util.UUID

internal suspend fun Context.handleSafFreeBytes(call: MethodCall, result: MethodChannel.Result) {
    val tree = Uri.parse(call.argument<String>("tree_uri").orEmpty())
    val available = withContext(Dispatchers.IO) {
        if (Build.VERSION.SDK_INT < 30 || tree.authority != "com.android.externalstorage.documents") {
            return@withContext null
        }
        val id = DocumentsContract.getTreeDocumentId(tree).substringBefore(':')
        val volume = getSystemService(StorageManager::class.java).storageVolumes.firstOrNull {
            (it.isPrimary && id == "primary") || id.equals(it.uuid, ignoreCase = true)
        }
        volume?.directory?.usableSpace?.takeIf { it > 0 }
    }
    result.success(available)
}

internal suspend fun Context.handleSafTransferFile(call: MethodCall, result: MethodChannel.Result) {
    val status = withContext(Dispatchers.IO) {
        transferToTree(
            call.argument<String>("tree_uri").orEmpty(),
            call.argument<String>("relative_dir").orEmpty(),
            call.argument<String>("file_name").orEmpty(),
            File(call.argument<String>("src_path").orEmpty()),
            call.argument<String>("playlist_header"),
        )
    }
    result.success(status)
}

// A document provider can return short reads, including in the middle of a song.
private fun InputStream.fillBlock(buffer: ByteArray): Int {
    var used = 0
    while (used < buffer.size) {
        val count = read(buffer, used, buffer.size - used)
        if (count < 0) break
        used += count
    }
    return used
}

private fun InputStream.matchesFile(source: File): Boolean = source.inputStream().use { input ->
    val left = ByteArray(128 * 1024)
    val right = ByteArray(left.size)
    do {
        val count = input.fillBlock(left)
        if (count != fillBlock(right) || !left.contentEquals(right)) return@use false
    } while (count == left.size)
    true
}

internal fun Context.transferToTree(
    tree: String,
    directory: String,
    name: String,
    source: File,
    playlistHeader: String?,
): String {
    require(source.isFile && source.length() > 0)
    require(SafDownloadHandler.sanitizeRelativeDir(directory) == directory)
    require(SafDownloadHandler.sanitizeFilename(name) == name)
    return SafDownloadHandler.withSafNameLock(tree, directory, name) {
        val parent = checkNotNull(SafDownloadHandler.ensureDocumentDir(this, Uri.parse(tree), directory))
        val existing = findSafChild(this, parent, name)
        if (existing != null) {
            if (!existing.isFile) return@withSafNameLock "conflict"
            if (existing.length() == source.length() &&
                contentResolver.openInputStream(existing.uri)?.use { it.matchesFile(source) } == true
            ) {
                return@withSafNameLock "same"
            }
            if (!(name.endsWith(".m3u8") || name.endsWith(".m3u")) || playlistHeader == null ||
                !playlistHeader.startsWith("#EXTM3U\n#MORNYE:") ||
                contentResolver.openInputStream(existing.uri)?.use {
                    val expected = playlistHeader.toByteArray()
                    val bytes = ByteArray(expected.size)
                    it.fillBlock(bytes) == bytes.size && bytes.contentEquals(expected)
                } != true
            ) {
                return@withSafNameLock "conflict"
            }
        }
        publishTransfer(parent, existing, name, source)
        "copied"
    }
}

private fun Context.publishTransfer(
    parent: DocumentFile,
    previous: DocumentFile?,
    name: String,
    source: File,
) {
    val extension = name.substringAfterLast('.')
    val mime = when (extension) {
        "jpg" -> "image/jpeg"
        "m3u8", "m3u" -> "audio/x-mpegurl"
        else -> SafDownloadHandler.mimeTypeForExt(extension)
    }
    val id = UUID.randomUUID()
    val staged = checkNotNull(parent.createFile(mime, ".mornye-$id.$extension"))
    var published = false
    var moved = false
    try {
        checkNotNull(contentResolver.openOutputStream(staged.uri, "wt")).use { output ->
            val count = source.inputStream().use { it.copyTo(output, 256 * 1024) }
            check(count > 0 && count == source.length())
            output.flush()
            (output as? FileOutputStream)?.fd?.sync()
        }
        if (previous != null) {
            check(previous.renameTo(".mornye-$id.previous.$extension"))
            moved = true
        }
        check(staged.renameTo(name) && staged.name == name)
        published = true
        previous?.delete()
    } finally {
        if (!published) {
            staged.delete()
            if (moved) previous?.renameTo(name)
        }
    }
}
