package com.zarz.mornye

import android.app.Activity
import android.app.AlertDialog
import android.app.WallpaperManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.core.graphics.ColorUtils
import java.text.NumberFormat
import kotlin.math.min
import org.json.JSONObject

/**
 * The preview starts opaque. Fade only the surfaces the launcher would
 * paint translucent. Keep the words, controls and artwork in place.
 */
internal class WidgetPreviewFade(widget: View, layout: Int, coversCard: Boolean) {
    private val surface: ImageView?
    private val rim: ImageView? = widget.findViewById(R.id.player_widget_rim)
    private val fill: ImageView? = widget.findViewById(R.id.player_widget_pour)
    private val tiny = layout == R.layout.widget_player_tiny

    init {
        val card = widget.findViewById<ImageView>(R.id.player_widget_background)
        val picture = widget.findViewById<ImageView>(R.id.player_widget_cover)
        surface = when {
            coversCard -> null
            // The idle gradient replaces the card. A full cover hides it.
            layout == R.layout.widget_mornye && card.imageAlpha == 0 -> picture
            layout == R.layout.widget_mornye && picture.visibility == View.VISIBLE -> null
            else -> card
        }
    }

    fun set(percent: Int) {
        val alpha = playerWidgetBackgroundAlpha(percent)
        surface?.imageAlpha = alpha
        fill?.imageAlpha = alpha
        val edge = if (surface == null || tiny) 0 else playerWidgetRimAlpha(percent)
        rim?.imageAlpha = edge
        rim?.visibility = if (edge > 0) View.VISIBLE else View.GONE
    }
}

/** Bottom sheet that styles one player or downloads widget, previewing the real widget live. */
class PlayerWidgetConfigurationActivity : Activity() {
    companion object {
        private const val EDIT_DEFAULTS = "com.zarz.mornye.EDIT_PLAYER_WIDGET_DEFAULTS"
        private const val EDIT_DOWNLOADS_DEFAULTS = "com.zarz.mornye.EDIT_DOWNLOADS_WIDGET_DEFAULTS"

        /** The tallest the preview grows, in dp; a taller widget is drawn smaller. */
        private const val PREVIEW_MAX_HEIGHT = 220

        private fun provider(context: Context, downloads: Boolean) = ComponentName(
            context, if (downloads) DownloadQueueWidgetProvider::class.java else PlayerWidgetProvider::class.java,
        )

        /** Launchers can omit the Edit shortcut even on reconfigurable widgets. */
        fun openFromSettings(activity: Activity, downloads: Boolean) {
            val manager = AppWidgetManager.getInstance(activity)
            val ids = manager.getAppWidgetIds(provider(activity, downloads)).sortedArray()
            fun open(id: Int) {
                activity.startActivity(Intent(activity, PlayerWidgetConfigurationActivity::class.java).apply {
                    if (id == PlayerWidgetStyle.DEFAULTS) action = if (downloads) EDIT_DOWNLOADS_DEFAULTS else EDIT_DEFAULTS
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                })
            }
            if (ids.size <= 1) {
                open(ids.firstOrNull() ?: PlayerWidgetStyle.DEFAULTS)
                return
            }
            val labels = ids.mapIndexed { index, id ->
                val (width, height) = PlayerWidgetProvider.dimensions(activity, manager, id)
                activity.getString(R.string.player_widget_instance, index + 1, width, height)
            }
            AlertDialog.Builder(activity)
                .setTitle(if (downloads) R.string.download_widget_select else R.string.player_widget_select)
                .setItems(labels.toTypedArray()) { _, index -> open(ids[index]) }
                .setNegativeButton(android.R.string.cancel, null)
                .show()
        }
    }

    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var downloads = false
    private var theme = "artwork"
    private var showArtist = true
    private var showNext = true
    private var transparency = 0
    private var look = PLAYER_WIDGET_COVERS
    private var shape = ""
    private var mornye = false
    private var cover: Bitmap? = null
    private lateinit var state: JSONObject
    private lateinit var sheet: View
    private lateinit var preview: FrameLayout
    private lateinit var fade: WidgetPreviewFade
    private val percent by lazy { NumberFormat.getPercentInstance() }
    private val tiles = mutableListOf<Pair<String, LinearLayout>>()
    private val segments = mutableListOf<Pair<String, TextView>>()
    private val shapes = mutableListOf<Pair<String, LinearLayout>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val defaults = widgetId == PlayerWidgetStyle.DEFAULTS
        if (defaults && intent.action != EDIT_DEFAULTS && intent.action != EDIT_DOWNLOADS_DEFAULTS) { finish(); return }
        val manager = AppWidgetManager.getInstance(this)
        downloads = if (defaults) {
            intent.action == EDIT_DOWNLOADS_DEFAULTS
        } else {
            manager.getAppWidgetInfo(widgetId)?.provider == provider(this, downloads = true)
        }
        state = PlayerWidgetProvider.state(this)
        cover = PlayerWidgetProvider.cover(this, state)
        mornye = OutsideLook.read(this).mornye
        if (downloads) {
            val style = DownloadWidgetStyle.read(DownloadQueueWidgetProvider.preferences(this), widgetId, mornye)
            theme = style.theme
            transparency = style.transparency
            shape = style.shape
        } else {
            val style = PlayerWidgetStyle.read(PlayerWidgetProvider.preferences(this), widgetId)
            theme = style.theme
            showArtist = style.artist
            showNext = style.next
            transparency = style.transparency
            look = style.look
            shape = style.shape
        }

        setContentView(R.layout.widget_player_configure)
        if (downloads) {
            findViewById<TextView>(R.id.config_title).setText(R.string.download_widget_name)
            findViewById<TextView>(R.id.config_description).setText(R.string.download_widget_customize)
            for (id in intArrayOf(R.id.config_layout_title, R.id.config_looks, R.id.config_look_description)) {
                findViewById<View>(id).visibility = View.GONE
            }
            findViewById<View>(R.id.config_artist_row).visibility = View.GONE
        }
        sheet = findViewById(R.id.config_sheet)
        preview = findViewById(R.id.config_preview)
        val bottomPadding = sheet.paddingBottom
        sheet.setOnApplyWindowInsetsListener { view, insets ->
            val (top, bottom) = if (android.os.Build.VERSION.SDK_INT >= 30) {
                insets.getInsets(WindowInsets.Type.systemBars()).let { it.top to it.bottom }
            } else {
                @Suppress("DEPRECATION") (insets.systemWindowInsetTop to insets.systemWindowInsetBottom)
            }
            view.setPadding(view.paddingLeft, view.paddingTop, view.paddingRight, bottomPadding + bottom)
            // A long sheet scrolls below the clock instead of covering it.
            view.layoutParams = (view.layoutParams as FrameLayout.LayoutParams).apply { topMargin = top + dp(16) }
            insets
        }
        findViewById<View>(R.id.config_scrim).setOnClickListener { finish() }

        val themes = findViewById<LinearLayout>(R.id.config_themes)
        val colors = if (downloads) {
            listOf(
                "system" to if (mornye) R.string.download_widget_colors_plain else R.string.download_widget_colors_system,
                "artwork" to R.string.player_widget_artwork,
                "dark" to R.string.player_widget_dark,
            )
        } else {
            listOf(
                "artwork" to R.string.player_widget_artwork,
                "light" to R.string.player_widget_light,
                "dark" to R.string.player_widget_dark,
            )
        }
        colors.forEachIndexed { index, (key, label) ->
            val tile = themeTile(key, getString(label))
            themes.addView(tile, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                if (index > 0) marginStart = dp(12)
            })
            tiles += key to tile
        }

        val looks = findViewById<LinearLayout>(R.id.config_looks)
        listOf(
            PLAYER_WIDGET_COVERS to
                if (mornye) R.string.player_widget_layout_mornye else R.string.player_widget_layout_covers,
            PLAYER_WIDGET_DETAILED to R.string.player_widget_layout_detailed,
            PLAYER_WIDGET_CLASSIC to R.string.player_widget_layout_classic,
        ).forEachIndexed { index, (key, label) ->
            val segment = TextView(this).apply {
                text = getString(label)
                textSize = 14f
                gravity = Gravity.CENTER
                isClickable = true
                isFocusable = true
                setOnClickListener {
                    if (look != key) { look = key; refresh() }
                }
            }
            looks.addView(segment, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply {
                if (index > 0) marginStart = dp(2)
            })
            segments += key to segment
        }

        val artist = findViewById<Switch>(R.id.config_artist)
        artist.isChecked = showArtist
        artist.setOnCheckedChangeListener { _, checked -> showArtist = checked; refresh() }
        findViewById<View>(R.id.config_artist_row).setOnClickListener { artist.toggle() }
        val next = findViewById<Switch>(R.id.config_next)
        next.isChecked = showNext
        next.setOnCheckedChangeListener { _, checked -> showNext = checked; refresh() }
        findViewById<View>(R.id.config_next_row).setOnClickListener { next.toggle() }

        val cuts = findViewById<LinearLayout>(R.id.config_shapes)
        listOf(
            "" to R.string.player_widget_shape_app,
            CoverShape.SHAPES.id to R.string.player_widget_shape_shapes,
            CoverShape.ROUNDED.id to R.string.player_widget_shape_rounded,
            CoverShape.CIRCLE.id to R.string.player_widget_shape_circle,
        ).forEachIndexed { index, (key, label) ->
            val tile = shapeTile(key, getString(label))
            cuts.addView(tile, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                if (index > 0) marginStart = dp(8)
            })
            shapes += key to tile
        }

        // One step of the bar is five percent.
        val clear = findViewById<SeekBar>(R.id.config_transparency)
        clear.progress = transparency / 5
        clear.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar, progress: Int, fromUser: Boolean) {
                if (transparency == progress * 5) return
                transparency = progress * 5
                showTransparency()
            }
            override fun onStartTrackingTouch(bar: SeekBar) = Unit
            override fun onStopTrackingTouch(bar: SeekBar) = Unit
        })

        val save = findViewById<TextView>(R.id.config_save)
        val canPin = defaults && Build.VERSION.SDK_INT >= 26 &&
            runCatching { manager.isRequestPinAppWidgetSupported }.getOrDefault(false)
        val manual = if (downloads) R.string.download_widget_manual else R.string.player_widget_manual
        if (defaults) {
            save.setText(if (canPin) R.string.player_widget_add else R.string.player_widget_save_defaults)
            val new = if (downloads) R.string.download_widget_new else R.string.player_widget_new
            findViewById<TextView>(R.id.config_description).setText(if (canPin) new else manual)
        }
        save.setOnClickListener {
            if (downloads) {
                downloadStyle().save(DownloadQueueWidgetProvider.preferences(this), widgetId)
            } else {
                style().save(PlayerWidgetProvider.preferences(this), widgetId)
            }
            if (defaults) {
                if (canPin && Build.VERSION.SDK_INT >= 26) {
                    val provider = provider(this, downloads)
                    if (!runCatching { manager.requestPinAppWidget(provider, null, null) }.getOrDefault(false)) {
                        Toast.makeText(this, manual, Toast.LENGTH_LONG).show()
                    }
                }
                finish()
                return@setOnClickListener
            }
            val app = applicationContext
            val id = widgetId
            if (downloads) {
                DownloadQueueWidgetProvider.redraw(app)
            } else {
                PlayerWidgetProvider.widgetExecutor.execute { PlayerWidgetProvider.update(app, intArrayOf(id)) }
            }
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
            finish()
        }
        refresh()

        // Emphasized-decelerate entrance, as Material 3 sheets do.
        sheet.alpha = 0f
        sheet.post {
            sheet.translationY = sheet.height.toFloat()
            sheet.alpha = 1f
            sheet.animate().translationY(0f).setDuration(400)
                .setInterpolator(PathInterpolator(0.05f, 0.7f, 0.1f, 1f)).start()
        }
    }

    override fun onDestroy() {
        if (::preview.isInitialized) preview.removeCallbacks(redraw)
        cover?.recycle()
        cover = null
        super.onDestroy()
    }

    /** The placed widget's own size in dp, or a 4x2 stand-in before a launcher gives one. */
    private fun previewSize(available: Int): Pair<Int, Int> {
        if (widgetId != PlayerWidgetStyle.DEFAULTS) {
            val (width, height) =
                PlayerWidgetProvider.dimensions(this, AppWidgetManager.getInstance(this), widgetId, 0, 0)
            if (width > 0 && height > 0) return width to height
        }
        return min(available, 380) to 148
    }

    private fun style() = PlayerWidgetStyle(theme, showArtist, transparency, look, shape, showNext)

    private fun downloadStyle() = DownloadWidgetStyle(theme, transparency, shape)

    /** Draws the preview again once covers that it lacks have loaded. */
    private val redraw = Runnable {
        if (!isFinishing && !isDestroyed) refresh()
    }
    private val loaded: () -> Unit = {
        runOnUiThread {
            if (!isFinishing && !isDestroyed) {
                preview.removeCallbacks(redraw)
                preview.postOnAnimation(redraw)
            }
        }
    }

    private fun refresh() {
        preview.removeCallbacks(redraw)
        val density = resources.displayMetrics.density
        val available = (resources.displayMetrics.widthPixels / density).toInt() - 48
        // Layouts differ by size, so the preview is the widget at its own size.
        val (width, height) = previewSize(available)
        val scale = playerWidgetPreviewScale(width, height, available, PREVIEW_MAX_HEIGHT)
        // The row's progress fill is drawn into a bitmap. Start with its
        // full colour so the slider can move in either direction.
        val player = style().copy(transparency = 0)
        val views = if (downloads) {
            DownloadQueueWidgetProvider.render(this, downloadStyle().copy(transparency = 0), width, height, null, loaded)
        } else {
            PlayerWidgetProvider.render(this, state, cover, player, width, height, loaded = loaded)
        }
        val widget = views.apply(this, preview).apply {
            pivotX = 0f
            pivotY = 0f
            scaleX = scale
            scaleY = scale
        }
        val covered = !downloads && views.layoutId == R.layout.widget_covers &&
            CoversWidget.plan(state, player, width, height).coversCard
        fade = WidgetPreviewFade(widget, views.layoutId, covered)
        preview.removeAllViews()
        preview.layoutParams = preview.layoutParams.apply { this.height = (height * scale * density).toInt() }
        preview.addView(
            InertFrame(this).apply {
                addView(widget, FrameLayout.LayoutParams((width * density).toInt(), (height * density).toInt()))
            },
            FrameLayout.LayoutParams(
                (width * scale * density).toInt(), (height * scale * density).toInt(), Gravity.CENTER_HORIZONTAL,
            ),
        )
        val covers = downloads || look == PLAYER_WIDGET_COVERS
        for (id in intArrayOf(R.id.config_shape_title, R.id.config_shapes)) {
            findViewById<View>(id).visibility = if (covers) View.VISIBLE else View.GONE
        }
        findViewById<View>(R.id.config_next_row).visibility = if (covers && !downloads) View.VISIBLE else View.GONE
        val detail = getString(
            when (look) {
                PLAYER_WIDGET_CLASSIC -> R.string.player_widget_layout_classic_description
                PLAYER_WIDGET_DETAILED -> R.string.player_widget_layout_detailed_description
                else -> if (mornye) {
                    R.string.player_widget_layout_mornye_description
                } else {
                    R.string.player_widget_layout_covers_description
                }
            },
        )
        // A station has no length, so its Detailed widget draws no line.
        val lineless = look == PLAYER_WIDGET_DETAILED && state.optBoolean("canPlay") && state.optLong("duration") <= 0 &&
            playerWidgetShowsProgress(playerWidgetSize(width, height), height)
        findViewById<TextView>(R.id.config_look_description).text =
            if (lineless) "$detail ${getString(R.string.player_widget_layout_no_length)}" else detail
        showTransparency()
        for ((key, tile) in tiles) select(tile, key == theme)
        for ((key, tile) in shapes) selectShape(tile, key == shape)
        segments.forEachIndexed { index, (key, segment) -> selectSegment(segment, key == look, index, segments.size) }
    }

    private fun showTransparency() {
        fade.set(transparency)
        // A see-through widget needs something behind it to be judged.
        preview.background = if (transparency > 0) wallpaperStandIn else null
        findViewById<TextView>(R.id.config_transparency_value).text = percent.format(transparency / 100.0)
    }

    /**
     * The wallpaper cannot be read without a storage permission, its main
     * colors can: a wash of them stands in for it behind the preview.
     */
    private val wallpaperStandIn by lazy {
        val colors = if (Build.VERSION.SDK_INT >= 27) {
            runCatching { WallpaperManager.getInstance(this).getWallpaperColors(WallpaperManager.FLAG_SYSTEM) }.getOrNull()
        } else null
        val first = colors?.primaryColor?.toArgb() ?: 0xff6f7f95.toInt()
        val second = (colors?.secondaryColor ?: colors?.tertiaryColor)?.toArgb()
            ?: ColorUtils.blendARGB(first, if (ColorUtils.calculateLuminance(first) > 0.5) Color.BLACK else Color.WHITE, 0.3f)
        GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(first, second)).apply {
            cornerRadius = if (Build.VERSION.SDK_INT >= 31) {
                resources.getDimension(android.R.dimen.system_app_widget_background_radius)
            } else dp(28).toFloat()
        }
    }

    /** The shape itself, with its label below; the app's own when [key] is empty. */
    private fun shapeTile(key: String, label: String): LinearLayout {
        val cut = CoverShape.parse(key) ?: OutsideLook.read(this).shape
        val accent = getColor(R.color.widgetAccent)
        val outline = if (key.isEmpty() && mornye) {
            OutsideArt.card(Box.around(24f, 24f, 21f).rect(), MornyeWidget.CORNER)
        } else {
            cut.path(SoftShape.COOKIE9, 24f, 24f, 23f)
        }
        val picture = OutsideArt.sheet(this, 48f, 48f) { canvas ->
            canvas.drawPath(outline, OutsideArt.fill(accent))
            if (key.isEmpty()) {
                OutsideArt.icon(
                    this, canvas, R.drawable.ic_notification_mornye, 24f, 24f, 24f, getColor(R.color.widgetOnAccent),
                )
            }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            isClickable = true
            isFocusable = true
            contentDescription = label
            setPadding(dp(2), dp(10), dp(2), dp(10))
            addView(ImageView(context).apply { setImageBitmap(picture) }, LinearLayout.LayoutParams(dp(48), dp(48)))
            addView(TextView(context).apply {
                text = label
                textSize = 13f
                gravity = Gravity.CENTER
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(6)
            })
            setOnClickListener {
                if (shape != key) { shape = key; refresh() }
            }
        }
    }

    private fun selectShape(tile: LinearLayout, selected: Boolean) {
        tile.background = GradientDrawable().apply {
            setColor(if (selected) getColor(R.color.widgetTrack) else Color.TRANSPARENT)
            cornerRadius = dp(20).toFloat()
        }
        (tile.getChildAt(1) as TextView).apply {
            setTextColor(getColor(if (selected) R.color.widgetTextPrimary else R.color.widgetTextSecondary))
            typeface = Typeface.create("sans-serif-medium", if (selected) Typeface.BOLD else Typeface.NORMAL)
        }
        tile.isSelected = selected
    }

    /** A swatch drawn from the theme's real palette, with its label below. */
    private fun themeTile(key: String, label: String): LinearLayout {
        // The card, a cover on it, a line of words and a button.
        val (card, art, words, button) = if (mornye) {
            MornyeColors.of(this, key, CoversWidget.seed(state, cover), idle = false)
                .let { listOf(it.card, it.button, it.words, it.capsule) }
        } else {
            val palette = if (key == "system") if (OutsideArt.isDark(this)) "dark" else "light" else key
            PlayerWidgetProvider.palette(this, palette, PlayerWidgetProvider.seed(state))
                .let { listOf(it.container, it.tonal, it.onContainer, it.primary) }
        }
        val swatch = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(12), 0, dp(12), 0)
            addView(block(art, 28, 28, if (mornye) 5 else 8), LinearLayout.LayoutParams(dp(28), dp(28)))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(block(words, 36, 6, 3), LinearLayout.LayoutParams(dp(36), dp(6)))
                addView(block(button, 24, 12, 6), LinearLayout.LayoutParams(dp(24), dp(12)).apply { topMargin = dp(6) })
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8)
            })
            tag = card
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            isClickable = true
            contentDescription = label
            addView(swatch, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(76)))
            addView(TextView(context).apply {
                text = label
                textSize = 13f
                gravity = Gravity.CENTER
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(8)
            })
            setOnClickListener {
                if (theme != key) { theme = key; refresh() }
            }
        }
    }

    /** Selection morphs the swatch from a rounded square to a rounder, outlined one. */
    private fun select(tile: LinearLayout, selected: Boolean) {
        val swatch = tile.getChildAt(0)
        val accent = getColor(R.color.widgetAccent)
        swatch.background = GradientDrawable().apply {
            setColor(swatch.tag as Int)
            cornerRadius = dp(if (selected) 28 else 16).toFloat()
            setStroke(dp(if (selected) 3 else 1), if (selected) accent else getColor(R.color.widgetTrack))
        }
        (tile.getChildAt(1) as TextView).apply {
            setTextColor(if (selected) accent else getColor(R.color.widgetTextSecondary))
            typeface = Typeface.create("sans-serif-medium", if (selected) Typeface.BOLD else Typeface.NORMAL)
        }
        tile.isSelected = selected
    }

    /**
     * A connected button group: round outer ends, small inner corners, and
     * the chosen segment filled and fully round.
     */
    private fun selectSegment(segment: TextView, selected: Boolean, index: Int, count: Int) {
        val round = dp(24).toFloat()
        val inner = dp(8).toFloat()
        val start = if (selected || index == 0) round else inner
        val end = if (selected || index == count - 1) round else inner
        val rtl = resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL
        val left = if (rtl) end else start
        val right = if (rtl) start else end
        segment.background = GradientDrawable().apply {
            setColor(getColor(if (selected) R.color.widgetAccent else R.color.widgetTrack))
            cornerRadii = floatArrayOf(left, left, right, right, right, right, left, left)
        }
        segment.setTextColor(getColor(if (selected) R.color.widgetOnAccent else R.color.widgetTextPrimary))
        segment.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        segment.isSelected = selected
    }

    private fun block(color: Int, width: Int, height: Int, radius: Int) = View(this).apply {
        background = GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radius).toFloat()
            setSize(dp(width), dp(height))
        }
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    /** The preview shows the real widget but must not trigger its playback intents. */
    private class InertFrame(context: Context) : FrameLayout(context) {
        override fun onInterceptTouchEvent(event: MotionEvent) = true
    }
}
