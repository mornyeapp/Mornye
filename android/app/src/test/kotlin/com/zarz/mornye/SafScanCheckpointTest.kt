package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SafScanCheckpointTest {
    @get:Rule val directory = TemporaryFolder()

    @Test fun oldVideoRowsAreDiscardedAndNewAudioRowsCanResume() {
        val output = directory.newFile("scan.ndjson")
        val checkpoint = directory.newFile("scan.ndjson.state")
        output.writeText("""{"filePath":"camera.mp4"}""" + "\n")
        checkpoint.writeText("camera.mp4\t123\n")

        prepareSafScanCheckpoint(output, checkpoint)
        assertEquals("", output.readText())
        assertEquals(emptyMap<String, Long>(), loadSafScanCheckpoint(checkpoint.path))

        val audio = """{"filePath":"song.mp4"}""" + "\n"
        output.writeText(audio)
        checkpoint.appendText("song.mp4\t456\n")
        prepareSafScanCheckpoint(output, checkpoint)
        assertEquals(audio, output.readText())
        assertEquals(mapOf("song.mp4" to 456L), loadSafScanCheckpoint(checkpoint.path))
    }
}
