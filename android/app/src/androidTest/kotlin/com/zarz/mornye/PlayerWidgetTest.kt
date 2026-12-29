package com.zarz.mornye

import android.Manifest
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Bundle
import android.view.View
import android.widget.SeekBar
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Applies real RemoteViews through an Android widget host, including resizing. */
@RunWith(AndroidJUnit4::class)
class PlayerWidgetTest {
    @Test
    fun aNewWidgetInheritsDefaultsAndEditingOneLeavesTheOtherAlone() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("test_player_widget_style", android.content.Context.MODE_PRIVATE)
        prefs.edit().clear().commit()
        try {
            assertEquals(PlayerWidgetStyle("artwork", true, 0), PlayerWidgetStyle.read(prefs, 7))
            // The Layout choice is inherited with the rest.
            val defaults = PlayerWidgetStyle("light", false, 45, PLAYER_WIDGET_CLASSIC)
            defaults.save(prefs, PlayerWidgetStyle.DEFAULTS)
            assertEquals(defaults, PlayerWidgetStyle.read(prefs, 7))
            val custom = PlayerWidgetStyle("dark", true, 80)
            custom.save(prefs, 7)
            assertEquals(custom, PlayerWidgetStyle.read(prefs, 7))
            assertEquals(defaults, PlayerWidgetStyle.read(prefs, 8))
            assertEquals(defaults, PlayerWidgetStyle.read(prefs, PlayerWidgetStyle.DEFAULTS))
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun settingsEditsTheInstalledWidgetWithoutLauncherReconfiguration() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val manager = AppWidgetManager.getInstance(context)
        val provider = ComponentName(context, PlayerWidgetProvider::class.java)
        assumeTrue(manager.getAppWidgetIds(provider).isEmpty())
        val prefs = PlayerWidgetProvider.preferences(context)
        val defaults = PlayerWidgetStyle.read(prefs, PlayerWidgetStyle.DEFAULTS)
        val host = AppWidgetHost(context, 596)
        val id = host.allocateAppWidgetId()
        try {
            instrumentation.uiAutomation.adoptShellPermissionIdentity(Manifest.permission.BIND_APPWIDGET)
            try {
                assertTrue(manager.bindAppWidgetIdIfAllowed(id, provider))
            } finally {
                instrumentation.uiAutomation.dropShellPermissionIdentity()
            }
            PlayerWidgetStyle("dark", true, 20).save(prefs, id)
            val activity = instrumentation.startActivitySync(
                Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            val monitor = instrumentation.addMonitor(PlayerWidgetConfigurationActivity::class.java.name, null, false)
            try {
                instrumentation.runOnMainSync {
                    PlayerWidgetConfigurationActivity.openFromSettings(activity, downloads = false)
                }
                val editor = checkNotNull(instrumentation.waitForMonitorWithTimeout(monitor, 5000))
                try {
                    assertEquals(id, editor.intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0))
                    instrumentation.runOnMainSync {
                        val slider = editor.findViewById<SeekBar>(R.id.config_transparency)
                        assertEquals(4, slider.progress)
                        slider.progress = 13
                        editor.findViewById<View>(R.id.config_save).performClick()
                    }
                    assertEquals(PlayerWidgetStyle("dark", true, 65), PlayerWidgetStyle.read(prefs, id))
                    assertEquals(defaults, PlayerWidgetStyle.read(prefs, PlayerWidgetStyle.DEFAULTS))
                } finally {
                    instrumentation.runOnMainSync { editor.finish() }
                }
            } finally {
                instrumentation.removeMonitor(monitor)
                instrumentation.runOnMainSync { activity.finish() }
            }
        } finally {
            host.deleteHost()
            prefs.edit().remove("theme_$id").remove("artist_$id").remove("clear_$id").remove("look_$id").commit()
        }
    }

    @Test
    fun launcherRendersEverySizeAndAppearance() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val manager = AppWidgetManager.getInstance(context)
        val prefs = PlayerWidgetProvider.preferences(context)
        val previousState = prefs.getString("state", null)
        val title = "Widget rendering test"
        val state = JSONObject().apply {
            put("title", title)
            put("artist", "Test artist")
            put("canPlay", true)
            put("playing", true)
            put("canNext", true)
            put("canPrevious", false)
            put("background", 0xff6b3945L)
            put("duration", 200_000)
            put("position", 80_000)
            put("positionAt", System.currentTimeMillis())
            put("speed", 0.0)
            put("song", true)
            put("loved", true)
            put("shuffle", true)
            put("repeat", "one")
            put("quality", "FLAC 24-bit/96kHz")
            put("nextTitle", "The next song")
            put("nextArtist", "Test artist")
        }
        prefs.edit().putString("state", state.toString()).commit()
        // A two colour picture, so a crop or a scrim shows in the saved images.
        val coverFile = File(context.filesDir, "player-widget-cover.png")
        val previousCover = coverFile.takeIf { it.isFile }?.readBytes()
        Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888).also { picture ->
            Canvas(picture).apply {
                drawColor(0xffe0a040.toInt())
                drawRect(0f, 128f, 256f, 256f, Paint().apply { color = 0xff3060c0.toInt() })
            }
            coverFile.outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
            picture.recycle()
        }
        instrumentation.uiAutomation.adoptShellPermissionIdentity(Manifest.permission.BIND_APPWIDGET)
        try {
            instrumentation.runOnMainSync {
                val host = AppWidgetHost(context, 595)
                val id = host.allocateAppWidgetId()
                try {
                    assertTrue(manager.bindAppWidgetIdIfAllowed(
                        id, ComponentName(context, PlayerWidgetProvider::class.java),
                    ))
                    val info = manager.getAppWidgetInfo(id)
                    assertNotNull(info)
                    // One size for each layout, narrowest first: one cell, one
                    // column four rows high, two and four cells of one row,
                    // then 2x2, 3x2, 4x2, a tall size and 4x4. The smallest
                    // a launcher allows comes first.
                    val sizes = listOf(
                        40 to 40, 93 to 102, 93 to 420, 140 to 156, 180 to 102, 373 to 102,
                        230 to 102, 276 to 102, 276 to 56, 553 to 51,
                        120 to 120, 180 to 204, 300 to 160, 373 to 204, 220 to 350, 373 to 420,
                    )
                    val cases = listOf(PLAYER_WIDGET_DETAILED, PLAYER_WIDGET_CLASSIC).flatMap { look ->
                        sizes.map { (width, height) -> Triple(width, height, look) }
                    }
                    for ((width, height, look) in cases) {
                        val size = playerWidgetLayoutSize(look, width, height)
                        val classic = look == PLAYER_WIDGET_CLASSIC
                        assertEquals(classic, size.name.startsWith("CLASSIC"))
                        manager.updateAppWidgetOptions(id, Bundle().apply {
                            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width)
                            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width)
                            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, height)
                            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
                        })
                        // The three appearances without a cover, then Artwork with one.
                        for (variant in listOf("artwork", "light", "dark", "cover")) {
                            val theme = if (variant == "cover") "artwork" else variant
                            val shown = if (variant == "cover") JSONObject(state.toString()).put("artworkKey", "test-cover") else state
                            // One appearance is see-through, so its calls are applied too.
                            val clear = if (theme == "light") 60 else 0
                            prefs.edit().putString("state", shown.toString())
                                .putString("theme_$id", theme).putInt("clear_$id", clear)
                                .putString("look_$id", look).commit()
                            PlayerWidgetProvider.update(context, intArrayOf(id))
                            val view = host.createView(context, id, info)
                            val titleView = view.findViewById<TextView>(R.id.player_widget_title)
                            assertNotNull("RemoteViews failed at $width x $height, $theme", titleView)
                            assertEquals(title, titleView.text.toString())
                            assertTrue(view.findViewById<android.view.View>(R.id.player_widget_play).isEnabled)
                            // Every row of four cells has previous and next; the cover sizes keep play alone.
                            val previous = view.findViewById<android.view.View>(R.id.player_widget_previous)
                            val next = view.findViewById<android.view.View>(R.id.player_widget_next)
                            val skips = playerWidgetIsRow(width, height) || size != PlayerWidgetSize.MINI &&
                                size != PlayerWidgetSize.TINY && size != PlayerWidgetSize.CLASSIC_COMPACT
                            for (button in listOf(previous, next)) {
                                assertEquals("skips at $width x $height, $look", skips, button?.visibility == View.VISIBLE)
                            }
                            if (skips) assertTrue(!previous.isEnabled && next.isEnabled)
                            val showsRim = clear > 0 && size != PlayerWidgetSize.TINY
                            assertEquals(
                                if (showsRim) View.VISIBLE else View.GONE,
                                view.findViewById<android.view.View>(R.id.player_widget_rim).visibility,
                            )
                            // A paused song 80 s into 200 s: two fifths along.
                            val progressShown = view.findViewById<View>(R.id.player_widget_progress_row)?.visibility == View.VISIBLE
                            assertEquals("progress at $width x $height", playerWidgetShowsProgress(size, height), progressShown)
                            if (progressShown) {
                                assertEquals(400, view.findViewById<android.widget.ProgressBar>(R.id.player_widget_progress).progress)
                            }
                            if (classic) {
                                // The classic look has none of the extras, at any size.
                                assertEquals(null, view.findViewById<View>(R.id.player_widget_progress_row))
                                assertEquals(null, view.findViewById<View>(R.id.player_widget_favorite))
                                assertEquals(null, view.findViewById<View>(R.id.player_widget_up_next))
                            }
                            if (size == PlayerWidgetSize.CLASSIC_COMPACT) {
                                // A cover narrower than the classic look allowed keeps play alone.
                                assertEquals(
                                    if (width < PLAYER_WIDGET_CLASSIC_MIN) View.GONE else View.VISIBLE,
                                    view.findViewById<View>(R.id.player_widget_classic_text).visibility,
                                )
                            }
                            if (size == PlayerWidgetSize.IMMERSIVE) {
                                assertEquals("1:20", view.findViewById<TextView>(R.id.player_widget_elapsed).text.toString())
                                assertEquals("3:20", view.findViewById<TextView>(R.id.player_widget_duration).text.toString())
                                assertEquals("FLAC 24-bit/96kHz", view.findViewById<TextView>(R.id.player_widget_quality_text).text.toString())
                                assertTrue(view.findViewById<TextView>(R.id.player_widget_up_next).text.contains("The next song"))
                                assertEquals(View.VISIBLE, view.findViewById<View>(R.id.player_widget_favorite).visibility)
                                assertEquals(View.VISIBLE, view.findViewById<View>(R.id.player_widget_shuffle_shape).visibility)
                                assertEquals(View.VISIBLE, view.findViewById<View>(R.id.player_widget_repeat_shape).visibility)
                            }
                            val density = context.resources.displayMetrics.density
                            val pixelsWide = (width * density).toInt()
                            val pixelsHigh = (height * density).toInt()
                            view.measure(
                                View.MeasureSpec.makeMeasureSpec(pixelsWide, View.MeasureSpec.EXACTLY),
                                View.MeasureSpec.makeMeasureSpec(pixelsHigh, View.MeasureSpec.EXACTLY),
                            )
                            view.layout(0, 0, pixelsWide, pixelsHigh)
                            val bitmap = Bitmap.createBitmap(pixelsWide, pixelsHigh, Bitmap.Config.ARGB_8888)
                            view.draw(Canvas(bitmap))
                            File(context.cacheDir, "player-widget-$look-$width-$height-$variant.png").outputStream().use {
                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                            }
                            bitmap.recycle()
                        }
                    }
                } finally {
                    host.deleteHost()
                    prefs.edit().remove("theme_$id").remove("artist_$id").remove("clear_$id").remove("look_$id").commit()
                }
            }
        } finally {
            instrumentation.uiAutomation.dropShellPermissionIdentity()
            if (previousCover != null) coverFile.writeBytes(previousCover) else coverFile.delete()
            prefs.edit().putString("state", previousState).commit()
            PlayerWidgetProvider.update(context)
        }
    }
}
