package com.zarz.mornye

import android.net.Uri
import android.os.Bundle
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SafPublicationMimeTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val authority = "com.mornye.test.documents.lookup"
    private val treeUri = DocumentsContract.buildTreeDocumentUri(authority, "root")

    private fun reset(): DocumentFile {
        context.contentResolver.call(Uri.parse("content://$authority.control"), "lookup.reset", null, Bundle().apply {
            putString("targetPackage", context.packageName)
        })
        return requireNotNull(DocumentFile.fromTreeUri(context, treeUri))
    }

    @Test
    fun dlnaDocumentStreamsRangesAndReleasesHandles() {
        val song = requireNotNull(findSafChild(context, reset(), "Song.flac"))
        val files = DlnaDocuments(context)
        try {
            val input = files.open(song.uri.toString())
            val id = input.getValue("id")
            assertEquals(8L, input.getValue("size"))
            assertArrayEquals("igi".toByteArray(), files.read(id, 2, 3))
            assertArrayEquals("or".toByteArray(), files.read(id, 0, 2))
            assertArrayEquals("al".toByteArray(), files.read(id, 6, 8))
            files.close(id)
            assertTrue(runCatching { files.read(id, 0, 1) }.isFailure)
        } finally {
            files.closeAll()
        }
    }

    @Test
    fun deviceTransferKeepsOtherFilesAndRefreshesOnlyItsPlaylist() {
        val parent = reset()
        val source = File.createTempFile("transfer", ".tmp", context.cacheDir)
        val tree = treeUri.toString()
        val header = "#EXTM3U\n#MORNYE:example\n"
        try {
            val bytes = ByteArray(300000) { (it % 251).toByte() }
            source.writeBytes(bytes)
            val song = "Été.flac"
            val directory = "Music/Band/Album"
            assertEquals("copied", context.transferToTree(tree, directory, song, source, null))
            assertEquals("same", context.transferToTree(tree, directory, song, source, null))
            source.writeBytes(bytes.clone().apply { this[lastIndex] = 3 })
            assertEquals("conflict", context.transferToTree(tree, directory, song, source, null))
            val album = directory.split('/').fold(parent) { folder, name ->
                requireNotNull(findSafChild(context, folder, name))
            }
            val saved = requireNotNull(findSafChild(context, album, song))
            assertArrayEquals(bytes, context.contentResolver.openInputStream(saved.uri)?.use { it.readBytes() })
            assertEquals("copied", context.transferToTree(tree, directory, "cover.jpg", source, null))
            assertEquals("image/jpeg", findSafChild(context, album, "cover.jpg")?.type)

            for (playlist in listOf("Mix.m3u8", "Mix.m3u")) {
                source.writeText(header + "./Music/Band/Album/" + song)
                assertEquals("copied", context.transferToTree(tree, "", playlist, source, header))
                assertEquals("audio/x-mpegurl", findSafChild(context, parent, playlist)?.type)
                source.writeText(header + "Second.flac")
                assertEquals("conflict", context.transferToTree(tree, "", playlist, source, header + "other"))
                assertEquals("copied", context.transferToTree(tree, "", playlist, source, header))
                assertEquals("same", context.transferToTree(tree, "", playlist, source, header))
            }
        } finally {
            source.delete()
        }
    }

    @Test
    fun deferredVariantsUseTheFinishedAudioExtensionBeforeCheckingForCollisions() {
        val parent = reset()
        val request = JSONObject()
            .put("saf_tree_uri", treeUri.toString()).put("defer_saf_publish", true)
            .put("allow_quality_variant", true).put("quality_variant_collision_only", true)
            .put("quality_variant", "qv_1234").put("saf_file_name", "Track - qv_1234.flac")
        for ((index, expected) in listOf("Track.opus", "Track - 128kbps.opus").withIndex()) {
            val source = File.createTempFile("native_saf_work_", ".opus", context.cacheDir)
            try {
                val bytes = "OggS fixture $index".toByteArray()
                source.writeBytes(bytes)
                val result = JSONObject().put("saf_deferred_publish", true)
                    .put("resolved_file_name", "Track - qv_1234.opus")
                    .put("quality_variant_file_name", "Track - 128kbps.opus")
                val input = NativeDownloadFinalizer.FinalizeInput("example", request, JSONObject(), JSONObject(), result)
                val state = NativeDownloadFinalizer.FinalizeState(
                    source.path, "Track - 128kbps.opus", "best", null, 48000, 128, "opus",
                )
                NativeDownloadFinalizer.publishDeferredSafOutput(context, input, state)
                assertEquals(expected, state.fileName)
                assertEquals(expected, result.getString("file_name"))
                val document = requireNotNull(findSafChild(context, parent, expected))
                assertEquals("audio/ogg", document.type)
                assertArrayEquals(bytes, context.contentResolver.openInputStream(document.uri)?.use { it.readBytes() })
            } finally {
                source.delete()
            }
        }
        assertNull(findSafChild(context, parent, "Track.flac"))
    }

    @Test
    fun everyPublicationPathRetainsAudioMimeAndBytesAfterOpaqueRename() {
        val bytes = ByteArray(16384) { (it % 251).toByte() }
        val source = File(context.cacheDir, "publish-mime-${System.nanoTime()}.tmp").apply { writeBytes(bytes) }
        try {
            for ((extension, mime) in listOf("flac" to "audio/flac", "mp3" to "audio/mpeg", "m4a" to "audio/mp4", "opus" to "audio/opus")) {
                for (mode in 0..3) {
                    val parent = reset()
                    val name = "EjAj - Lej Mi Pół.$extension"
                    val uri = requireNotNull(when (mode) {
                        0 -> SafDownloadHandler.writeFileToSaf(context, treeUri.toString(), "", name, mime, source.path)
                        1 -> SafDownloadHandler.writeFileToSafUnique(context, treeUri.toString(), "", name, mime, source.path)?.uri
                        2 -> SafDownloadHandler.writeFileToSafCollisionAware(context, treeUri.toString(), "", name, "Variant.$extension", mime, source.path)?.uri
                        else -> SafDownloadHandler.writeFileToSafIfAbsent(context, treeUri.toString(), "", name, mime, source.path)?.uri
                    })
                    val published = Uri.parse(uri)
                    assertEquals("$extension/$mode", mime, context.contentResolver.getType(published))
                    assertEquals(name, findSafChild(context, parent, name)?.name)
                    assertArrayEquals(bytes, context.contentResolver.openInputStream(published)?.use { it.readBytes() })
                    assertNull(findSafChild(context, parent, "$name.partial"))
                    assertNull(findSafChild(context, parent, name.removeSuffix(".$extension") + ".partial.$extension"))
                    assertNull(findSafChild(context, parent, SafDownloadHandler.buildStagedSafFileName(name)))
                    val stats = requireNotNull(context.contentResolver.call(
                        Uri.parse("content://$authority.control"), "lookup.stats", null, null,
                    ))
                    val created = requireNotNull(stats.getStringArrayList("createdNames"))
                    assertTrue(
                        "$extension/$mode: $created",
                        created.isNotEmpty() && created.all { it.startsWith(".") },
                    )
                    assertNotNull(source.takeIf { it.exists() })
                }
            }
        } finally { source.delete() }
    }

    @Test
    fun replacementHidesBackupAndRemovesLegacyTemporaryFiles() {
        val parent = reset()
        val legacy = listOf("Song.partial.flac", "Song.flac.partial", "Song.flac.replaced")
        for (name in legacy) requireNotNull(parent.createFile("audio/flac", name))
        context.contentResolver.call(
            Uri.parse("content://$authority.control"), "lookup.clearCounters", null, null,
        )
        val bytes = ByteArray(16384) { (it % 251).toByte() }
        val source = File(context.cacheDir, "publish-replacement-${System.nanoTime()}.tmp")
            .apply { writeBytes(bytes) }
        try {
            val uri = requireNotNull(SafDownloadHandler.writeFileToSaf(
                context, treeUri.toString(), "", "Song.flac", "audio/flac", source.path,
            ))
            assertArrayEquals(bytes, context.contentResolver.openInputStream(Uri.parse(uri))?.use { it.readBytes() })
            assertEquals("audio/flac", context.contentResolver.getType(Uri.parse(uri)))
            for (name in legacy + listOf(".Song.partial.flac", ".Song.flac.replaced")) {
                assertNull(name, findSafChild(context, parent, name))
            }
            val stats = requireNotNull(context.contentResolver.call(
                Uri.parse("content://$authority.control"), "lookup.stats", null, null,
            ))
            assertEquals(listOf(".Song.partial.flac"), stats.getStringArrayList("createdNames"))
            assertEquals(
                listOf(".Song.flac.replaced", "Song.flac"),
                stats.getStringArrayList("renamedNames"),
            )
        } finally { source.delete() }
    }
}
