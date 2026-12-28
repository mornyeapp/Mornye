package com.zarz.mornye

import android.app.Notification
import android.graphics.Bitmap
import android.view.View
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = 31, maxSdkVersion = 35)
@Suppress("DEPRECATION") // Inspect the actual RemoteViews sent to SystemUI.
class RunNotificationTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    private fun notification(part: Float, maker: String): Notification {
        val icon = Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888)
        return OutsideNotices.builder(context, DownloadNotices.CHANNEL_ID)
            .showRun(
                context, "Title", "Artist", icon, RunBar(part, OutsideArt.BRAND, icon),
                live = true, chip = "1/2", allowCustomViews = supportsRunViews(maker, maker),
            )
            .build()
    }

    @Test
    fun oppoProgressNeverRequiresAnAppLayout() {
        for (part in listOf(-1f, 0f, 0.5f, 1f)) {
            val notice = notification(part, "OPPO")
            assertNull(notice.contentView)
            assertNull(notice.bigContentView)
            assertNull(notice.headsUpContentView)
            assertEquals("Title", notice.extras.getCharSequence(Notification.EXTRA_TITLE))
            assertEquals("Artist", notice.extras.getCharSequence(Notification.EXTRA_TEXT))
            assertNotNull(notice.getLargeIcon())
            assertEquals(part < 0, notice.extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE))
            if (part >= 0) {
                assertEquals(100, notice.extras.getInt(Notification.EXTRA_PROGRESS_MAX))
                assertEquals((part * 100).toInt(), notice.extras.getInt(Notification.EXTRA_PROGRESS))
            }
            // Rebuild the template as SystemUI would, including the layout
            // inflation that failed on the affected phone.
            instrumentation.runOnMainSync {
                val template = Notification.Builder.recoverBuilder(context, notice).createContentView()
                assertEquals("android", context.resources.getResourcePackageName(template.layoutId))
                assertNotNull(template.apply(context, FrameLayout(context)))
            }
        }
    }

    @Test
    fun supportedDevicesKeepBothLayoutsForKnownProgress() {
        val notice = notification(0.5f, "other")
        instrumentation.runOnMainSync {
            for (views in listOf(notice.contentView, notice.bigContentView)) {
                assertEquals(R.layout.notification_run, views.layoutId)
                val view = views.apply(context, FrameLayout(context))
                assertNotNull(view.findViewById<View>(R.id.run_title))
            }
        }
        val waiting = notification(-1f, "other")
        assertNull(waiting.contentView)
        assertNull(waiting.bigContentView)
        assertTrue(waiting.extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE))
    }
}
