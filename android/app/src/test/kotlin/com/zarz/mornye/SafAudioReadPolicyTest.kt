package com.zarz.mornye

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SafAudioReadPolicyTest {
    @get:Rule
    val volume = TemporaryFolder()

    @Test
    fun readsOnlyRealAudioFilesInsideTheSelectedTree() {
        val folder = volume.newFolder("Download", "Mornye", "Disc 1")
        val song = File(folder, "awake.m4a").apply { createNewFile() }
        File(folder, "notes.txt").createNewFile()
        val tree = "primary:Download/Mornye"
        val id = "$tree/Disc 1/awake.m4a"
        assertEquals(song.canonicalFile, safTreeAudioFile(volume.root, tree, id))
        assertNull(safTreeAudioFile(volume.root, tree, "$tree/Disc 1/notes.txt"))
        assertNull(safTreeAudioFile(volume.root, tree, "$tree/Disc 1/gone.m4a"))
        assertNull(safTreeAudioFile(volume.root, tree, "$tree/Disc 1/../Disc 1/awake.m4a"))
        assertNull(safTreeAudioFile(volume.root, tree, "$tree//Disc 1/awake.m4a"))
        assertNull(safTreeAudioFile(volume.root, "primary:Download/Morn", id))
        assertNull(safTreeAudioFile(volume.root, "1234-5678:Download/Mornye", id))
    }

    @Test
    fun rejectsLinksOutsideTheTreeAndSupportsRemovableStorage() {
        val folder = volume.newFolder("Music")
        val song = File(folder, "音 楽.FLAC").apply { createNewFile() }
        val tree = "1234-5678:Music"
        assertEquals(song.canonicalFile, safTreeAudioFile(volume.root, tree, "$tree/${song.name}"))
        val other = volume.newFolder("Elsewhere")
        val outside = File(other, "outside.flac").apply { createNewFile() }
        Files.createSymbolicLink(File(folder, "disc").toPath(), other.toPath())
        Files.createSymbolicLink(File(folder, "song.flac").toPath(), outside.toPath())
        assertNull(safTreeAudioFile(volume.root, tree, "$tree/disc/outside.flac"))
        assertNull(safTreeAudioFile(volume.root, tree, "$tree/song.flac"))
    }
}
