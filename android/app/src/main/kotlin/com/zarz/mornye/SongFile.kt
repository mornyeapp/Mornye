package com.zarz.mornye

import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import java.io.FileInputStream
import java.io.IOException

/**
 * Opens a song to read from its start. A song of a chosen folder comes as a
 * lease ([SafPlaybackLeases]), which Android may refuse to open again: that
 * one is read through a duplicate. `song_file.h` does the same for C++.
 */
internal object SongFile {
    private const val LEASE = "/proc/self/fd/"

    fun open(path: String): FileInputStream = try {
        FileInputStream(path)
    } catch (error: IOException) {
        duplicate(path) ?: throw error
    }

    private fun duplicate(path: String): FileInputStream? {
        if (!path.startsWith(LEASE)) return null
        val lease = path.removePrefix(LEASE).toIntOrNull() ?: return null
        val copy = ParcelFileDescriptor.fromFd(lease)
        try {
            Os.lseek(copy.fileDescriptor, 0, OsConstants.SEEK_SET)
        } catch (error: Exception) {
            copy.close()
            throw error
        }
        return ParcelFileDescriptor.AutoCloseInputStream(copy)
    }
}
