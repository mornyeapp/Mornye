package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SafDocumentIdentityTest {
    private val authority = "org.example.documents"
    private val documentId = "account:Music/Album/01 Song.flac"

    @Test
    fun treeAndDirectUrisUseTheSamePersistedKey() {
        val expected = "saf-document:b3JnLmV4YW1wbGUuZG9jdW1lbnRz:$documentId"
        for (segments in listOf(
            listOf("tree", "account:Music", "document", documentId),
            listOf("tree", "account:Music/Album", "document", documentId),
            listOf("document", documentId),
        )) {
            assertEquals(expected, safDocumentMatchKey("content", authority, segments))
        }
    }

    @Test
    fun decodedDocumentIdsKeepCaseUnicodeAndLiteralPercentEscapes() {
        for (id in listOf("Opaque-A", "account:Music/夜/100%20 Real.flac")) {
            val key = safDocumentMatchKey("content", authority, listOf("document", id))
            assertEquals("saf-document:b3JnLmV4YW1wbGUuZG9jdW1lbnRz:$id", key)
            assertNotEquals(key, safDocumentMatchKey("content", "org.other.documents", listOf("document", id)))
        }
        assertNotEquals(
            safDocumentMatchKey("content", authority, listOf("document", "Opaque-A")),
            safDocumentMatchKey("content", authority, listOf("document", "opaque-a")),
        )
    }

    @Test
    fun malformedOrNonDocumentUrisDoNotGainAnIdentity() {
        for (segments in listOf(
            emptyList(),
            listOf("tree", "account:Music"),
            listOf("document", ""),
            listOf("tree", "", "document", documentId),
            listOf("album", "one", "document", documentId),
        )) {
            assertNull(safDocumentMatchKey("content", authority, segments))
        }
        assertNull(safDocumentMatchKey("https", authority, listOf("document", documentId)))
        assertNull(safDocumentMatchKey("content", null, listOf("document", documentId)))
    }

    @Test
    fun onlyKeysThatNoOtherStandsForAreStored() {
        val names = listOf("Music/Été.flac", "music/été.flac", "Music/Été", "music/été")
        val roots = listOf(
            "/storage/emulated/0", "/storage/emulated/legacy", "/storage/self/primary",
            "/sdcard", "/mnt/sdcard",
        )
        val paths = roots.flatMap { root -> names.map { "$root/$it" } }
        val files = roots.flatMap { root ->
            listOf(
                "file://$root/Music/%C3%89t%C3%A9.flac", "file://$root/music/%c3%89t%c3%a9.flac",
                "file://$root/Music/%C3%89t%C3%A9", "file://$root/music/%c3%89t%c3%a9",
            )
        }
        val provider = "content://com.android.externalstorage.documents/document/"
        val uri = provider + "primary%3AMusic%2F%C3%89t%C3%A9.flac"
        val document = safDocumentMatchKey(
            "content", "com.android.externalstorage.documents",
            listOf("document", "primary:Music/Été.flac"),
        )!!
        val card = provider + "ABCD-1234%3AMusic%2FA.flac"
        val keys = (paths + files + listOf(uri, document, card)).toSet()
        val plain: (String) -> String? = { "/sdcard/Music/Été.flac".takeIf { _ -> it == uri } }

        assertEquals(paths.take(4).toSet() + card, storedPathKeys(uri, keys, plain))
        // A CUE track is looked up by its whole URI alone.
        assertEquals(
            paths.take(4).toSet() + setOf(uri, document, card),
            storedPathKeys("$uri#track01", keys, plain),
        )
        // Without the plain path its other spellings have to stay.
        val alone = setOf(uri, document, "/sdcard/Music/A.flac", "file:///sdcard/Music/B.flac")
        assertEquals(alone, storedPathKeys(uri, alone, plain))
    }
}
