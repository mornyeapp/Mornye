package com.zarz.mornye

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream

private const val EXTERNAL_DOCUMENTS = "com.android.externalstorage.documents"

internal fun Context.safVolumeDirectory(tree: Uri): File? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || tree.authority != EXTERNAL_DOCUMENTS) return null
    val id = DocumentsContract.getTreeDocumentId(tree).substringBefore(':')
    return getSystemService(StorageManager::class.java).storageVolumes.firstOrNull {
        (it.isPrimary && id == "primary") || id.equals(it.uuid, ignoreCase = true)
    }?.directory
}

/** Null where the system does not tell. */
internal fun Context.safFreeBytes(tree: Uri): Long? = try {
    safVolumeDirectory(tree)?.usableSpace?.takeIf { it > 0 }
} catch (_: Exception) {
    null
}

/** ExternalStorageProvider uses volume:relative/path IDs. Never resolve a
 * provider-supplied display name or a MediaStore ID from an error message. */
internal fun safTreeAudioFile(volume: File, treeId: String, documentId: String): File? {
    val volumeId = treeId.substringBefore(':')
    if (volumeId.isEmpty() || ':' !in treeId) return null
    val folder = treeId.substringAfter(':')
    val prefix = if (folder.isEmpty()) treeId else "$treeId/"
    if (!documentId.startsWith(prefix)) return null
    val relative = documentId.substringAfter(':')
    if (relative.any { it == ':' || it == '\\' || it == '\u0000' } ||
        relative.split('/').any { it.isEmpty() || it == "." || it == ".." }
    ) return null
    val file = File(volume.canonicalFile, relative)
    if (file.extension.lowercase() !in libraryScanAudioExtensions) return null
    // Refuse links in either the selected folder or one of its children.
    return file.takeIf { it.canonicalFile == it && it.isFile }
}

/** Some devices deny ExternalStorageProvider access to its own MediaStore
 * row. Try the app's independent read access only within a still-granted
 * external storage tree. Keep the SAF URI as the identity everywhere. */
private fun Context.grantedAudioFile(uri: Uri): File? {
    if (uri.scheme != "content" || uri.authority != EXTERNAL_DOCUMENTS ||
        uri.query != null || uri.fragment != null
    ) return null
    val parts = uri.pathSegments
    if (parts.size != 4 || parts[0] != "tree" || parts[2] != "document") return null
    val permission = checkUriPermission(
        uri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION,
    )
    if (permission != PackageManager.PERMISSION_GRANTED) return null
    return safTreeAudioFile(safVolumeDirectory(uri) ?: return null, parts[1], parts[3])
}

internal inline fun <T : Any> Context.readSafAudio(
    uri: Uri,
    openDocument: () -> T?,
    openFile: (File) -> T,
): T? {
    val document = try {
        openDocument()
    } catch (failure: Exception) {
        if (failure !is SecurityException && failure !is FileNotFoundException) throw failure
        val file = grantedAudioFile(uri) ?: throw failure
        return openFile(file)
    }
    // A provider that just stopped can return null instead of throwing.
    return document ?: grantedAudioFile(uri)?.let(openFile)
}

internal fun Context.openSafAudioDescriptor(uri: Uri): ParcelFileDescriptor? = readSafAudio(
    uri,
    { contentResolver.openFileDescriptor(uri, "r") },
    { ParcelFileDescriptor.open(it, ParcelFileDescriptor.MODE_READ_ONLY) },
)

internal fun Context.openSafAudioStream(uri: Uri): InputStream? = readSafAudio(
    uri, { contentResolver.openInputStream(uri) }, { it.inputStream() },
)
