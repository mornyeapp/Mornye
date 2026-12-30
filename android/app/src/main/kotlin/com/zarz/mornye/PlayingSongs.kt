package com.zarz.mornye

import android.content.Context
import android.net.Uri
import xyz.luan.audioplayers.OpenSongs

/** Call before [document] is emptied: both playback engines go on with a copy of it. */
internal fun Context.keepPlaying(document: Uri) {
    val key = safDocumentKey(document)
    DescriptorSource.beforeWrite(key, cacheDir)
    if (!OpenSongs.isOpen(key)) return
    contentResolver.openFileDescriptor(document, "r")?.use { file ->
        SongBytes(file.fileDescriptor).use { bytes ->
            bytes.keep(cacheDir)
            bytes.reading { copy -> OpenSongs.continueWith(key, requireNotNull(copy)) }
        }
    }
}
