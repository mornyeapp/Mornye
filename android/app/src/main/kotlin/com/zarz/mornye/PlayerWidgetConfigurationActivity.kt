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
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.core.graphics.ColorUtils
import java.text.NumberFormat
import org.json.JSONObject

/** Bottom sheet that styles one player widget, previewing the real widget live. */
class PlayerWidgetConfigurationActivity : Activity() {
    companion object {
        private const val EDIT_DEFAULTS = "com.zarz.mornye.EDIT_PLAYER_WIDGET_DEFAULTS"

        /** The tallest the preview grows, in dp; a taller widget is drawn smaller. */
        private const val PREVIEW_MAX_HEIGHT = 220

        /** Launchers can omit the Edit shortcut even on reconfigurable widgets. */
        fun openFromSettings(activity: Activity) {
            val manager = AppWidgetManager.getInstance(activity)
            val provider = ComponentName(activity, PlayerWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(provider).sortedArray()
            fun open(id: Int) {
                activity.startActivity(Intent(activity, PlayerWidgetConfigurationActivity::class.java).apply {
                    if (id == PlayerWidgetStyle.DEFAULTS) action = EDIT_DEFAULTS
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                })
            }
            if (ids.size <= 1) {
                open(ids.firstOrNull() ?: PlayerWidgetStyle.DEFAULTS)
                return
            }
            val labels = ids.mapIndexed { index, id ->
                val (width, height) = PlayerWidgetProvider.dimensions(manager, id)
                activity.getString(R.string.player_widget_instance, index + 1, width, height)
            }
            AlertDialog.Builder(activity)
                .setTitle(R.string.player_widget_select)
                .setItems(labels.toTypedArray()) { _, index -> open(ids[index]) }
                .setNegativeButton(android.R.string.cancel, null)
                .show()
        }
    }

    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var theme = "artwork"
    private var showArtist = true
    private var transparency = 0
    private var look = "detailed"
    private var cover: Bitmap? = null
    private lateinit var state: JSONObject
    private lateinit var sheet: View
    private lateinit var preview: FrameLayout
    private val tiles = mutableListOf<Pair<String, LinearLayout>>()
    private val segments = mutableListOf<Pair<String, TextView>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val defaults = widgetId == PlayerWidgetStyle.DEFAULTS
        if (defaults && intent.action != EDIT_DEFAULTS) { finish(); return }
        val prefs = PlayerWidgetProvider.preferences(this)
        val style = PlayerWidgetStyle.read(prefs, widgetId)
        theme = style.theme
        showArtist = style.artist
        transparency = style.transparency
        look = style.look
        state = PlayerWidgetProvider.state(this)
        cover = PlayerWidgetProvider.cover(this, state)

        setContentView(R.layout.widget_player_configure)
        sheet = findViewById(R.id.config_sheet)
        preview = findViewById(R.id.config_preview)
        val bottomPadding = sheet.paddingBottom
        sheet.setOnApplyWindowInsetsListener { view, insets ->
            val bottom = if (android.os.Build.VERSION.SDK_INT >= 30) {
                insets.getInsets(WindowInsets.Type.systemBars()).bottom
            } else {
                @Suppress("DEPRECATION") insets.systemWindowInsetBottom
            }
            view.setPadding(view.paddingLeft, view.paddingTop, view.paddingRight, bottomPadding + bottom)
            insets
        }
        findViewById<View>(R.id.config_scrim).setOnClickListener { finish() }

        val themes = findViewById<LinearLayout>(R.id.config_themes)
        listOf(
            "artwork" to R.string.player_widget_artwork,
            "light" to R.string.player_widget_light,
            "dark" to R.string.player_widget_dark,
        ).forEachIndexed { index, (key, label) ->
            val tile = themeTile(key, getString(label))
            themes.addView(tile, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                if (index > 0) marginStart = dp(12)
            })
            tiles += key to tile
        }

        val looks = findViewById<LinearLayout>(R.id.config_looks)
        listOf(
            "detailed" to R.string.player_widget_layout_detailed,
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

        // One step of the bar is five percent.
        val clear = findViewById<SeekBar>(R.id.config_transparency)
        clear.progress = transparency / 5
        clear.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar, progress: Int, fromUser: Boolean) {
                if (transparency == progress * 5) return
                transparency = progress * 5
                refresh()
            }
            override fun onStartTrackingTouch(bar: SeekBar) = Unit
            override fun onStopTrackingTouch(bar: SeekBar) = Unit
        })

        val save = findViewById<TextView>(R.id.config_save)
        val manager = AppWidgetManager.getInstance(this)
        val canPin = defaults && Build.VERSION.SDK_INT >= 26 &&
            runCatching { manager.isRequestPinAppWidgetSupported }.getOrDefault(false)
        if (defaults) {
            save.setText(if (canPin) R.string.player_widget_add else R.string.player_widget_save_defaults)
            findViewById<TextView>(R.id.config_description).setText(
                if (canPin) R.string.player_widget_new else R.string.player_widget_manual,
            )
        }
        save.setOnClickListener {
            PlayerWidgetStyle(theme, showArtist, transparency, look).save(prefs, widgetId)
            if (defaults) {
                if (canPin && Build.VERSION.SDK_INT >= 26) {
                    val provider = ComponentName(this, PlayerWidgetProvider::class.java)
                    if (!runCatching { manager.requestPinAppWidget(provider, null, null) }.getOrDefault(false)) {
                        Toast.makeText(this, R.string.player_widget_manual, Toast.LENGTH_LONG).show()
                    }
                }
                finish()
                return@setOnClickListener
            }
            val app = applicationContext
            val id = widgetId
            PlayerWidgetProvider.widgetExecutor.execute {
                PlayerWidgetProvider.update(app, intArrayOf(id))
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
        cover?.recycle()
        cover = null
        super.onDestroy()
    }

    /** The placed widget's own size in dp, or a 4x2 stand-in before a launcher gives one. */
    private fun previewSize(available: Int): Pair<Int, Int> {
        if (widgetId != PlayerWidgetStyle.DEFAULTS) {
            val options = AppWidgetManager.getInstance(this).getAppWidgetOptions(widgetId)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            if (width > 0 && height > 0) return width to height
        }
        return available to 148
    }

    private fun refresh() {
        val density = resources.displayMetrics.density
        val available = (resources.displayMetrics.widthPixels / density).toInt() - 48
        // Layouts differ by size, so the preview is the widget at its own size.
        val (width, height) = previewSize(available)
        val scale = playerWidgetPreviewScale(width, height, available, PREVIEW_MAX_HEIGHT)
        val views = PlayerWidgetProvider.render(this, state, cover, theme, showArtist, width, height, transparency, look)
        val widget = views.apply(this, preview).apply {
            pivotX = 0f
            pivotY = 0f
            scaleX = scale
            scaleY = scale
        }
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
        val classic = look == PLAYER_WIDGET_CLASSIC
        val detail = getString(
            if (classic) R.string.player_widget_layout_classic_description
            else R.string.player_widget_layout_detailed_description,
        )
        // A station has no length, so its widget draws no line in either layout.
        val lineless = !classic && state.optBoolean("canPlay") && state.optLong("duration") <= 0 &&
            playerWidgetShowsProgress(playerWidgetSize(width, height), height)
        findViewById<TextView>(R.id.config_look_description).text =
            if (lineless) "$detail ${getString(R.string.player_widget_layout_no_length)}" else detail
        // A see-through widget needs something behind it to be judged.
        preview.background = if (transparency > 0) wallpaperStandIn else null
        findViewById<TextView>(R.id.config_transparency_value).text =
            NumberFormat.getPercentInstance().format(transparency / 100.0)
        for ((key, tile) in tiles) select(tile, key == theme)
        segments.forEachIndexed { index, (key, segment) -> selectSegment(segment, key == look, index, segments.size) }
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

    /** A swatch drawn from the theme's real palette, with its label below. */
    private fun themeTile(key: String, label: String): LinearLayout {
        val colors = PlayerWidgetProvider.palette(this, key, PlayerWidgetProvider.seed(state))
        val swatch = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(12), 0, dp(12), 0)
            addView(block(colors.tonal, 28, 28, 8), LinearLayout.LayoutParams(dp(28), dp(28)))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(block(colors.onContainer, 36, 6, 3), LinearLayout.LayoutParams(dp(36), dp(6)))
                addView(block(colors.primary, 24, 12, 6), LinearLayout.LayoutParams(dp(24), dp(12)).apply { topMargin = dp(6) })
            }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8)
            })
            tag = colors.container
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
