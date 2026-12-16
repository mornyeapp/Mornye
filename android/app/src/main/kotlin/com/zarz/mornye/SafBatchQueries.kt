package com.zarz.mornye

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

private const val SAF_BATCH_WORKERS = 4

// A failed DocumentsProvider query must never be mistaken for a missing file.
// Unlike DocumentFile.exists(), this keeps null cursors/exceptions inconclusive.
internal fun Context.safExistsBatch(urisJson: String): String {
    val result = JSONObject()
    val uris = JSONArray(urisJson)
    val paths = ArrayList<String>(uris.length())
    for (index in 0 until uris.length()) {
        val path = uris.optString(index)
        if (path.isNotBlank()) paths.add(path)
    }
    if (paths.isEmpty()) return result.toString()

    val accessibleTrees = ConcurrentHashMap<String, Boolean>()
    val permissions = contentResolver.persistedUriPermissions
    val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
    val statuses = arrayOfNulls<String>(paths.size)

    fun probe(path: String): String {
        var status = "unknown"
        try {
            val uri = Uri.parse(path)
            val treeAccessible = if (DocumentsContract.isTreeUri(uri)) {
                val treeId = DocumentsContract.getTreeDocumentId(uri)
                val tree = DocumentsContract.buildTreeDocumentUri(uri.authority, treeId)
                accessibleTrees.computeIfAbsent(tree.toString()) {
                    val granted = permissions.any { it.uri == tree && it.isReadPermission }
                    if (!granted) false else {
                        val root = DocumentsContract.buildDocumentUriUsingTree(tree, treeId)
                        contentResolver.query(root, projection, null, null, null)?.use {
                            it.moveToFirst()
                        } == true
                    }
                }
            } else false
            contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                status = if (cursor.moveToFirst()) "found"
                    else if (treeAccessible &&
                        !cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING, false))
                        "missing" else "unknown"
            }
        } catch (_: Exception) {
            // Revoked permission, offline storage and provider errors: retain row.
        }
        return status
    }

    val workers = minOf(SAF_BATCH_WORKERS, paths.size)
    if (workers <= 1) {
        for (i in paths.indices) statuses[i] = probe(paths[i])
    } else {
        val next = AtomicInteger(0)
        val pool = Executors.newFixedThreadPool(workers)
        try {
            val futures = List(workers) {
                pool.submit {
                    while (true) {
                        val i = next.getAndIncrement()
                        if (i >= paths.size) break
                        statuses[i] = probe(paths[i])
                    }
                }
            }
            futures.forEach { it.get() }
        } finally {
            pool.shutdownNow()
        }
    }
    for (i in paths.indices) {
        result.put(paths[i], statuses[i] ?: "unknown")
    }
    return result.toString()
}

/**
 * Resolve SAF file last-modified values for a list of content URIs.
 * Returns JSON object mapping uri -> lastModified (unix millis).
 */
internal fun MainActivity.getSafFileModTimes(urisJson: String): String {
    val result = JSONObject()
    val uris = try {
        JSONArray(urisJson)
    } catch (_: Exception) {
        JSONArray()
    }
    val paths = ArrayList<String>(uris.length())
    for (i in 0 until uris.length()) {
        val uriStr = uris.optString(i, "")
        if (uriStr.isNotBlank()) paths.add(uriStr)
    }
    if (paths.isEmpty()) return result.toString()

    val projection = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
    )
    val modTimes = arrayOfNulls<Long>(paths.size)

    fun probe(uriStr: String): Long? {
        return try {
            val uri = Uri.parse(uriStr)
            contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val modIndex = cursor.getColumnIndex(
                        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                    )
                    if (modIndex >= 0 && !cursor.isNull(modIndex)) {
                        cursor.getLong(modIndex)
                    } else {
                        0L
                    }
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }

    val workers = minOf(SAF_BATCH_WORKERS, paths.size)
    if (workers <= 1) {
        for (i in paths.indices) modTimes[i] = probe(paths[i])
    } else {
        val next = AtomicInteger(0)
        val pool = Executors.newFixedThreadPool(workers)
        try {
            val futures = List(workers) {
                pool.submit {
                    while (true) {
                        val i = next.getAndIncrement()
                        if (i >= paths.size) break
                        modTimes[i] = probe(paths[i])
                    }
                }
            }
            futures.forEach { it.get() }
        } finally {
            pool.shutdownNow()
        }
    }
    for (i in paths.indices) {
        modTimes[i]?.let { result.put(paths[i], it) }
    }
    return result.toString()
}
