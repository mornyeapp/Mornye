package com.zarz.mornye

import android.content.ContentResolver
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = Build.VERSION_CODES.R)
class SafAudioReadTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test
    fun providerDeniedAudioCanStillBeScannedAndOpenedForPlaybackWithTheTreeGrant() {
        val storage = context.getSystemService(StorageManager::class.java)
        val root = requireNotNull(storage.primaryStorageVolume.directory)
        val dir = requireNotNull(context.getExternalFilesDir(null))
        val file = File.createTempFile("saf test ", ".m4a", dir)
        try {
            val fixture = NativeDownloadFinalizer.runFFmpegArguments(arrayOf(
                "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
                "-t", "1", "-c:a", "aac", "-metadata", "title=Tree scan", file.path,
            ))
            assertTrue(fixture.second, fixture.first)
            val tree = DocumentsContract.buildTreeDocumentUri(
                "com.android.externalstorage.documents",
                "primary:${dir.relativeTo(root).path}",
            )
            val document = DocumentsContract.buildDocumentUriUsingTree(
                tree, "primary:${file.relativeTo(root).path}",
            )
            var granted = true
            // Simulate an external storage provider that cannot open its own
            // MediaStore row. The app can read this real file independently.
            val denied = object : ContextWrapper(context) {
                override fun getContentResolver(): ContentResolver =
                    throw SecurityException("com.android.externalstorage has no access to content://media")

                override fun checkUriPermission(uri: Uri, pid: Int, uid: Int, modeFlags: Int): Int =
                    if (granted && uri == document && modeFlags == Intent.FLAG_GRANT_READ_URI_PERMISSION) {
                        PackageManager.PERMISSION_GRANTED
                    } else {
                        PackageManager.PERMISSION_DENIED
                    }
            }
            val metadata = requireNotNull(
                denied.readAudioMetadataFromUri(createCoreBackend(context), document, file.name),
            )
            assertEquals("Tree scan", metadata.getString("trackName"))
            assertEquals(44100, metadata.getInt("sampleRate"))
            val bytes = file.readBytes()
            val fromNullProvider = denied.readSafAudio(document, { null }, File::readBytes)
            assertTrue(requireNotNull(fromNullProvider).contentEquals(bytes))
            assertTrue(requireNotNull(denied.openSafAudioStream(document)).use { it.readBytes().contentEquals(bytes) })
            val lease = requireNotNull(SafPlaybackLeases.open(denied, document.toString()))
            try {
                assertTrue(File(lease.getValue("path")).readBytes().contentEquals(bytes))
            } finally {
                SafPlaybackLeases.close(lease.getValue("token"))
            }
            granted = false
            assertNull(denied.readSafAudio(document, { null }, File::readBytes))
            assertNull(SafPlaybackLeases.open(denied, document.toString()))
        } finally {
            file.delete()
        }
    }
}
