package com.zarz.mornye

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LockPlayerTest {
    private val song = mapOf("title" to "Song")
    private val on = mapOf("enabled" to true, "whilePaused" to false)

    @Test
    fun `the page comes for a song that plays`() {
        assertTrue(wantsLockPlayer(on, mapOf("song" to song, "playing" to true)))
        assertFalse(wantsLockPlayer(on, mapOf("song" to song, "playing" to false)))
        assertFalse(wantsLockPlayer(on, mapOf("song" to null, "playing" to true)))
    }

    @Test
    fun `a paused song stays only when that is wanted`() {
        val paused = mapOf("song" to song, "playing" to false)
        assertTrue(wantsLockPlayer(on + ("whilePaused" to true), paused))
        assertFalse(wantsLockPlayer(mapOf("enabled" to false, "whilePaused" to true), paused))
    }

    @Test
    fun `nothing comes before the app has told anything`() {
        assertFalse(wantsLockPlayer(null, null))
        assertFalse(wantsLockPlayer(on, null))
        assertFalse(wantsLockPlayer(null, mapOf("song" to song, "playing" to true)))
    }

    @Test
    fun `a pending start only survives a fast wake while the keyguard still shows`() {
        assertTrue(mayOpenLockPlayer(wanted = true, lit = false, locked = false))
        assertTrue(mayOpenLockPlayer(wanted = true, lit = true, locked = true))
        assertFalse(mayOpenLockPlayer(wanted = true, lit = true, locked = false))
        assertFalse(mayOpenLockPlayer(wanted = false, lit = true, locked = true))
        assertFalse(mayOpenLockPlayer(wanted = false, lit = false, locked = false))
    }

    @Test
    fun `makers with a permission of their own are known in any spelling`() {
        assertTrue(hasOwnLockScreenPermission("Xiaomi"))
        assertTrue(hasOwnLockScreenPermission("OPPO"))
        assertFalse(hasOwnLockScreenPermission("Google"))
        assertFalse(hasOwnLockScreenPermission("samsung"))
    }
}
