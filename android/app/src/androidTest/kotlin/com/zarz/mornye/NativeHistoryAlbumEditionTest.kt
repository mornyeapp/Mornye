package com.zarz.mornye

import android.content.ContentValues
import android.content.ContextWrapper
import android.content.pm.ApplicationInfo
import android.database.sqlite.SQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class NativeHistoryAlbumEditionTest {
    private val target = InstrumentationRegistry.getInstrumentation().targetContext

    @get:Rule
    val directory = TemporaryFolder(target.cacheDir)

    @Test
    fun standardAndDeluxeRetainTheirTracksQualityAndCover() {
        val context = object : ContextWrapper(target) {
            override fun getApplicationInfo() = ApplicationInfo(target.applicationInfo).apply {
                dataDir = directory.root.absolutePath
            }
        }
        fun track(edition: String, number: Int) = ContentValues().apply {
            put("id", "$edition-$number")
            put("track_name", "Song $number")
            put("artist_name", "Artist")
            put("album_name", edition)
            put("cover_url", "$edition.jpg")
            put("bit_depth", if (edition == "Album") 24 else 16)
            put("sample_rate", if (edition == "Album") 48000 else 44100)
            put("file_path", "/music/$edition/$number.flac")
            put("service", "example-provider")
            put("downloaded_at", "2026-01-01T00:00:00Z")
            if (number % 3 != 0) put("isrc", "ISRC$number")
            if (number % 3 == 1) put("spotify_id", "recording-$number")
        }
        val deluxe = "Album (Deluxe)"
        for ((edition, count) in listOf("Album" to 12, deluxe to 24)) {
            for (number in 1..count) {
                assertTrue(NativeHistoryStore.upsert(context, track(edition, number)))
            }
        }
        val collision = track(deluxe, 1).apply { put("file_path", "/music/Album/1.flac") }
        assertFalse(NativeHistoryStore.upsert(context, collision, existingFile = true))
        val retry = track("Album", 1).apply { put("id", "retry") }
        assertTrue(NativeHistoryStore.upsert(context, retry, existingFile = true))
        assertEquals("Album-1", retry.getAsString("id"))

        val path = File(directory.root, "app_flutter/history.db").absolutePath
        SQLiteDatabase.openDatabase(path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            db.rawQuery(
                """SELECT album_name, cover_url, bit_depth, sample_rate, COUNT(*) FROM history
                    GROUP BY album_name, cover_url, bit_depth, sample_rate ORDER BY album_name""",
                null,
            ).use { rows ->
                for ((edition, count) in listOf("Album" to 12, deluxe to 24)) {
                    assertTrue(rows.moveToNext())
                    assertEquals(edition, rows.getString(0))
                    assertEquals("$edition.jpg", rows.getString(1))
                    assertEquals(if (count == 12) 24 else 16, rows.getInt(2))
                    assertEquals(if (count == 12) 48000 else 44100, rows.getInt(3))
                    assertEquals(count, rows.getInt(4))
                }
                assertFalse(rows.moveToNext())
            }
        }
    }
}
