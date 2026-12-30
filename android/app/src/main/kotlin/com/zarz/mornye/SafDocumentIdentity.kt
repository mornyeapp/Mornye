package com.zarz.mornye

import android.net.Uri
import java.net.URLDecoder
import java.util.Base64
import java.util.Locale

private const val PRIMARY_STORAGE = "/storage/emulated/0"
private val primaryStorageAliases = listOf(
    "/storage/emulated/legacy", "/storage/self/primary", "/sdcard", "/mnt/sdcard",
)
private val primaryDocumentPrefix = "saf-document:" + Base64.getUrlEncoder().encodeToString(
    "com.android.externalstorage.documents".toByteArray(Charsets.UTF_8),
) + ":primary:"

// Keep this persisted key identical to Dart's path_match_keys.dart. A provider
// document ID identifies the file independently of the user's selected tree.
internal fun safDocumentMatchKey(
    scheme: String?,
    authority: String?,
    segments: List<String>,
): String? {
    if (scheme != "content" || authority.isNullOrEmpty()) return null
    val isDirect = segments.size == 2 && segments[0] == "document"
    val isTreeDocument = segments.size == 4 &&
        segments[0] == "tree" && segments[1].isNotEmpty() && segments[2] == "document"
    if ((!isDirect && !isTreeDocument) || segments.last().isEmpty()) return null
    val encodedAuthority = Base64.getUrlEncoder().encodeToString(
        authority.lowercase(Locale.ROOT).toByteArray(Charsets.UTF_8),
    )
    return "saf-document:$encodedAuthority:${segments.last()}"
}

/** The same document has one key, granted directly or through a folder. */
internal fun safDocumentKey(uri: Uri): String =
    safDocumentMatchKey(uri.scheme, uri.authority, uri.pathSegments) ?: uri.toString()

/**
 * The [keys] of [path] an index has to hold, like Dart's `buildStoredPathKeys`.
 * Whoever has one of those left out also has the key kept in its place.
 * [documentPath] is the plain path of a document in the shared storage.
 */
internal fun storedPathKeys(
    path: String,
    keys: Set<String>,
    documentPath: (String) -> String?,
): Set<String> {
    // The tracks of a CUE sheet share its document: only their URI differs.
    val virtual = path.contains('#')
    fun hasLower(plain: String?) = plain != null && plain.lowercase(Locale.ROOT) in keys
    return keys.filterNotTo(linkedSetOf()) { key ->
        when {
            key.startsWith("/") -> primaryStorageAliases.any {
                key.startsWith("$it/") && PRIMARY_STORAGE + key.substring(it.length) in keys
            }
            key.startsWith("file:///") -> !key.contains('?') && !key.contains('#') &&
                !key.contains("%2f", ignoreCase = true) && hasLower(decodedPath(key))
            virtual -> false
            key.startsWith(primaryDocumentPrefix) ->
                hasLower("$PRIMARY_STORAGE/" + key.substring(primaryDocumentPrefix.length))
            key.startsWith("content://") -> hasLower(documentPath(key))
            else -> false
        }
    }
}

private fun decodedPath(uri: String): String? = try {
    URLDecoder.decode(uri.substring("file://".length).replace("+", "%2B"), "UTF-8")
} catch (_: IllegalArgumentException) {
    null
}
