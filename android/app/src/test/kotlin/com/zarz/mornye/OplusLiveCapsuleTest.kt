package com.zarz.mornye

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OplusLiveCapsuleTest {
    @Test
    fun `detects OPPO OnePlus and realme brands case-insensitively`() {
        assertTrue(isOplusBrand("OPPO", "other"))
        assertTrue(isOplusBrand("other", "OnePlus"))
        assertTrue(isOplusBrand("realme", "other"))
        assertTrue(isOplusBrand(" oneplus ", "other"))
        assertFalse(isOplusBrand("Google", "google"))
        assertFalse(isOplusBrand("Samsung", "samsung"))
    }

    @Test
    fun `detects OPLUS devices from manufacturer brand or rom property`() {
        assertTrue(isOplusDevice("OnePlus", "OnePlus", ""))
        assertTrue(isOplusDevice("unknown", "unknown", "V16.0.0"))
        assertFalse(isOplusDevice("Google", "google", ""))
    }

    @Test
    fun `gates custom templates to API 37+ OPLUS devices with icon and chip`() {
        assertFalse(shouldAttachOplusCustomTemplate(sdkInt = 35, isOplus = true, hasIcon = true, chipText = "1/3"))
        assertFalse(shouldAttachOplusCustomTemplate(sdkInt = 36, isOplus = true, hasIcon = true, chipText = "1/3"))
        assertFalse(shouldAttachOplusCustomTemplate(sdkInt = 37, isOplus = false, hasIcon = true, chipText = "1/3"))
        assertFalse(shouldAttachOplusCustomTemplate(sdkInt = 37, isOplus = true, hasIcon = false, chipText = "1/3"))
        assertFalse(shouldAttachOplusCustomTemplate(sdkInt = 37, isOplus = true, hasIcon = true, chipText = "   "))
        assertTrue(shouldAttachOplusCustomTemplate(sdkInt = 37, isOplus = true, hasIcon = true, chipText = "1/3"))
    }

    @Test
    fun `measures trims and splits capsule text across latin CJK and emoji`() {
        assertEquals(5, capsuleTextWidth("Hello"))
        assertEquals(4, capsuleTextWidth("你好"))
        assertEquals(6, capsuleTextWidth("你a好b"))

        assertEquals("Short", trimCapsuleText("  Short  ", maxWidth = 12))
        val trimmed = trimCapsuleText("Very long song title here", maxWidth = 10)
        assertTrue("Expected width <= 10, got ${capsuleTextWidth(trimmed)}", capsuleTextWidth(trimmed) <= 10)
        assertTrue(trimmed.endsWith("…"))

        // Surrogate pair emoji should not be split in half.
        val emojiTrim = trimCapsuleText("🎵🎵🎵🎵🎵🎵🎵🎵", maxWidth = 5)
        assertTrue(capsuleTextWidth(emojiTrim) <= 5)

        val shortSplit = splitCapsuleText("Midnight", leftMaxWidth = 10, rightMaxWidth = 12)
        assertEquals("", shortSplit.left)
        assertEquals("Midnight", shortSplit.right)

        val longSplit = splitCapsuleText("Dancing in the moonlight tonight", leftMaxWidth = 10, rightMaxWidth = 12)
        assertTrue(longSplit.left.isNotEmpty())
        assertTrue(longSplit.right.isNotEmpty())
        assertTrue(capsuleTextWidth(longSplit.left) <= 10)
        assertTrue(capsuleTextWidth(longSplit.right) <= 12)
    }

    @Test
    fun `builds valid ColorOS 17 capsule and card JSON without subData`() {
        val capsule = JSONObject(
            buildOplusCapsuleJson(
                leftText = "Hello",
                rightText = "World",
                iconExtraKey = "test_icon",
            ),
        )
        val capsuleData = capsule.getJSONObject("capsuleData")
        assertEquals("t_sym", capsuleData.getString("type"))
        assertEquals("icon/test_icon", capsuleData.getJSONObject("firstIcon").getJSONObject("Icon").getString("icon"))
        assertEquals("Hello", capsuleData.getJSONObject("firstTitle").getString("text"))
        assertEquals("World", capsuleData.getJSONObject("lastTitle").getString("text"))
        assertEquals(4, capsuleData.getJSONObject("lastTitle").getInt("position"))

        val singleSided = JSONObject(
            buildOplusCapsuleJson(leftText = null, rightText = "2/5", iconExtraKey = "test_icon"),
        ).getJSONObject("capsuleData")
        assertFalse(singleSided.has("firstTitle"))
        assertEquals("2/5", singleSided.getJSONObject("lastTitle").getString("text"))

        val card = JSONObject(
            buildOplusCardJson(
                title = "Track",
                lines = listOf("Artist", "", "Album"),
                criticalContent = "Artist",
                iconExtraKey = "test_icon",
                actionLabels = listOf("Pause", "Cancel"),
                actionPiPrefix = "act_",
            ),
        )
        assertEquals("t_standard", card.getJSONObject("primaryData").getString("type"))
        assertEquals("t_sym_action", card.getJSONObject("criticalData").getString("type"))
        assertEquals(2, card.getJSONObject("primaryData").getJSONArray("labels").length())
        assertFalse(card.has("subData"))

        val ext = card.getJSONObject("extensionData")
        assertEquals("t_actions", ext.getString("type"))
        val btns = ext.getJSONArray("btns")
        assertEquals(2, btns.length())
        assertEquals("pi/act_0", btns.getJSONObject(0).getString("intent"))
        assertEquals("pi/act_1", btns.getJSONObject(1).getString("intent"))
    }

    @Test
    fun `resolves playback capsule content for track and synced lyric modes`() {
        val track = resolvePlaybackCapsuleContent(
            title = "Song",
            artist = "Artist",
            album = "Album",
            displayTitle = null,
            displaySubtitle = null,
            lyricLine = null,
            originalTitle = null,
            originalArtist = null,
        )
        assertNotNull(track)
        assertFalse(track!!.isLyric)
        assertEquals("Song", track.capsuleText)
        assertEquals("Song", track.cardTitle)
        assertEquals("Artist", track.cardSubtitle)
        assertEquals("Album", track.cardSubText)

        val lyric = resolvePlaybackCapsuleContent(
            title = "Current lyric line",
            artist = "Artist",
            album = "Album",
            displayTitle = "Current lyric line",
            displaySubtitle = null,
            lyricLine = "Current lyric line",
            originalTitle = "Song",
            originalArtist = "Artist",
        )
        assertNotNull(lyric)
        assertTrue(lyric!!.isLyric)
        assertEquals("Current lyric line", lyric.capsuleText)
        assertEquals("Current lyric line", lyric.cardTitle)
        assertEquals("Song · Artist", lyric.cardSubtitle)
        assertNull(lyric.cardSubText)

        assertNull(
            resolvePlaybackCapsuleContent(
                title = "   ",
                artist = "Artist",
                album = null,
                displayTitle = "",
                displaySubtitle = null,
                lyricLine = null,
                originalTitle = null,
                originalArtist = null,
            ),
        )
    }
}
