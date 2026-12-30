package com.zarz.mornye

import java.io.Closeable
import java.io.File
import java.io.FileDescriptor
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read
import kotlin.concurrent.write

/**
 * The bytes of a [document] that is being played. Saving tags empties the document before it is
 * filled again, so [keep] copies it first and every later read gets that copy.
 */
internal class SongBytes(private val document: FileDescriptor) : Closeable {
    private val gate = ReentrantReadWriteLock()
    private var copy: RandomAccessFile? = null

    /** Runs [block] with the copy, null while the document itself is to be read. */
    fun <T> reading(block: (FileDescriptor?) -> T): T = gate.read { block(copy?.fd) }

    /** Returns once no reader uses the document. The copy has no name, so nothing is left behind. */
    @Synchronized
    fun keep(folder: File) {
        if (gate.read { copy } != null) return
        val file = File.createTempFile("saf_playing_", null, folder)
        val output = FileOutputStream(file)
        // Read only: Android's media service refuses a file it could write to.
        val kept = try {
            RandomAccessFile(file, "r")
        } finally {
            file.delete()
        }
        try {
            // Places are given with each read, which leaves the player's own offset alone.
            val source = FileInputStream(document).channel
            val buffer = ByteBuffer.allocateDirect(256 * 1024)
            var done = 0L
            while (source.read(buffer, done) > 0) {
                done += buffer.position()
                buffer.flip()
                while (buffer.hasRemaining()) output.channel.write(buffer)
                buffer.clear()
            }
            if (done < source.size()) throw IOException("The song could not be copied")
        } catch (error: Exception) {
            kept.close()
            throw error
        } finally {
            output.close()
        }
        gate.write { copy = kept }
    }

    override fun close() = gate.write {
        copy?.close()
        copy = null
    }
}
