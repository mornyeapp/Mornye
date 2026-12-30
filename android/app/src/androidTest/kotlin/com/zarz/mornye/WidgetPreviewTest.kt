package com.zarz.mornye

import android.content.Intent
import android.graphics.Bitmap
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import android.widget.SeekBar
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.text.NumberFormat
import java.util.concurrent.FutureTask

@RunWith(AndroidJUnit4::class)
class WidgetPreviewTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test
    fun playerPreviewStaysMountedWhileChangingTransparency() = drag("EDIT_PLAYER_WIDGET_DEFAULTS")

    @Test
    fun downloadsPreviewStaysMountedWhileChangingTransparency() = drag("EDIT_DOWNLOADS_WIDGET_DEFAULTS")

    private fun drag(action: String) {
        val activity = instrumentation.startActivitySync(
            Intent(context, PlayerWidgetConfigurationActivity::class.java)
                .setAction("com.zarz.mornye.$action")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        try {
            onMain {
                val bar = activity.findViewById<SeekBar>(R.id.config_transparency)
                val label = activity.findViewById<TextView>(R.id.config_transparency_value)
                val preview = activity.findViewById<FrameLayout>(R.id.config_preview)
                val format = NumberFormat.getPercentInstance()
                bar.progress = 0
                val card = preview.getChildAt(0)
                val background = preview.findViewById<View>(R.id.player_widget_background)
                for (value in 1..20) {
                    bar.progress = value
                    assertEquals(format.format(value / 20.0), label.text.toString())
                    assertTrue(preview.background != null)
                }
                assertSame(card, preview.getChildAt(0))
                assertSame(background, preview.findViewById<View>(R.id.player_widget_background))
                bar.progress = 0
                assertNull(preview.background)
            }
        } finally {
            instrumentation.runOnMainSync { activity.finish() }
        }
    }

    @Test
    fun previewFadesTheSameLayersAsTheLauncher() = onMain {
        val parent = FrameLayout(context)
        val cover = Bitmap.createBitmap(42, 42, Bitmap.Config.ARGB_8888)
        val song = JSONObject().put("canPlay", true).put("duration", 100000).put("position", 50000)
        val style = PlayerWidgetStyle("dark", true, 0)
        fun check(name: String, covered: Boolean = false, draw: (PlayerWidgetStyle) -> RemoteViews) {
            val views = draw(style)
            val shown = views.apply(context, parent)
            val fade = WidgetPreviewFade(shown, views.layoutId, covered)
            for (percent in listOf(100, 35, 0)) {
                fade.set(percent)
                val expected = draw(style.copy(transparency = percent)).apply(context, parent)
                for (id in listOf(R.id.player_widget_background, R.id.player_widget_cover, R.id.player_widget_rim)) {
                    val actual = shown.findViewById<ImageView>(id) ?: continue
                    val other = expected.findViewById<ImageView>(id)
                    val part = "$name $percent " + context.resources.getResourceEntryName(id)
                    assertEquals(part, other.visibility, actual.visibility)
                    if (actual.visibility == View.VISIBLE) assertEquals(part, other.imageAlpha, actual.imageAlpha)
                }
                val fill = shown.findViewById<ImageView>(R.id.player_widget_pour)
                if (fill?.visibility == View.VISIBLE) {
                    assertEquals(name, playerWidgetBackgroundAlpha(percent), fill.imageAlpha)
                }
            }
        }
        try {
            check("tiny") {
                PlayerWidgetProvider.render(context, song, cover, it.copy(look = PLAYER_WIDGET_DETAILED), 84, 84)
            }
            check("classic row") {
                PlayerWidgetProvider.render(context, song, cover, it.copy(look = PLAYER_WIDGET_CLASSIC), 355, 76)
            }
            for ((w, h) in listOf(180 to 180, 200 to 360, 360 to 76)) {
                check("covers $w by $h", CoversWidget.plan(song, style, w, h).coversCard) {
                    CoversWidget.render(context, song, cover, it, w, h, null, null)
                }
            }
            check("photo") { MornyePlayer.render(context, song, cover, it, 82, 82, null, null) }
            check("gradient") { MornyePlayer.render(context, JSONObject(), null, it, 340, 155, null, null) }
            check("card") { MornyePlayer.render(context, song, cover, it, 340, 155, null, null) }
        } finally {
            cover.recycle()
        }
    }

    private fun onMain(check: () -> Unit) {
        val task = FutureTask { check() }
        instrumentation.runOnMainSync(task)
        task.get()
    }
}
