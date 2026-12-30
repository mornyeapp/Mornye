package com.zarz.mornye

import java.io.File
import java.io.FileDescriptor
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SongBytesTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val song = ByteArray(700_000) { (it * 31).toByte() }

    private fun read(descriptor: FileDescriptor, from: Int, count: Int): ByteArray {
        val buffer = ByteBuffer.allocate(count)
        val channel = FileInputStream(descriptor).channel
        while (buffer.hasRemaining()) {
            if (channel.read(buffer, from.toLong() + buffer.position()) <= 0) break
        }
        return buffer.array().copyOf(buffer.position())
    }

    @Test
    fun aRewrittenDocumentKeepsItsOldBytesForThePlayer() {
        val file = folder.newFile("song.flac").apply { writeBytes(song) }
        val copies = folder.newFolder("copies")
        RandomAccessFile(file, "r").use { document ->
            document.seek(1234)
            val bytes = SongBytes(document.fd)
            bytes.reading { assertNull(it) }

            bytes.keep(copies)
            assertEquals("the player's own place stays", 1234L, document.filePointer)
            assertTrue("no file is left behind", copies.list().isNullOrEmpty())
            file.writeBytes(ByteArray(50) { 1 })

            bytes.reading { copy ->
                assertArrayEquals(song, read(requireNotNull(copy), 0, song.size))
                assertArrayEquals(
                    song.copyOfRange(600_000, 600_100),
                    read(copy, 600_000, 100),
                )
            }
            // A second save changes nothing for the player.
            bytes.keep(copies)
            bytes.reading { assertArrayEquals(song, read(requireNotNull(it), 0, song.size)) }
            bytes.close()
            bytes.reading { assertNull(it) }
        }
    }

    @Test
    fun aWriteWaitsForAReadThatHasBegun() {
        val file = folder.newFile("song.flac").apply { writeBytes(song) }
        RandomAccessFile(file, "r").use { document ->
            val bytes = SongBytes(document.fd)
            val reading = CountDownLatch(1)
            val finish = CountDownLatch(1)
            val kept = CountDownLatch(1)
            val reader = thread {
                bytes.reading {
                    reading.countDown()
                    finish.await(10, TimeUnit.SECONDS)
                }
            }
            assertTrue(reading.await(10, TimeUnit.SECONDS))
            val writer = thread {
                bytes.keep(folder.root)
                kept.countDown()
            }
            assertFalse(kept.await(300, TimeUnit.MILLISECONDS))
            finish.countDown()
            assertTrue(kept.await(10, TimeUnit.SECONDS))
            reader.join()
            writer.join()
            bytes.reading { assertNotNull(it) }
            bytes.close()
        }
    }

    @Test
    fun aFailedCopyLeavesTheDocumentInUse() {
        val file = folder.newFile("song.flac").apply { writeBytes(song) }
        RandomAccessFile(file, "r").use { document ->
            val bytes = SongBytes(document.fd)
            assertTrue(runCatching { bytes.keep(File(folder.root, "missing")) }.isFailure)
            bytes.reading { assertNull(it) }
        }
    }
}
