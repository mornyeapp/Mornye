package com.zarz.mornye

import android.app.Application
import android.content.res.Configuration
import com.ryanheise.audioservice.AudioServicePlugin

class MornyeApplication : Application() {
    private var orientation = 0
    private var night = 0

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level != android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) LockPlayer.releaseStandby()
    }

    /** Widgets are drawn for one way of holding the screen, and by day or night. */
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val nextNight = newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK
        if (orientation == newConfig.orientation && night == nextNight) return
        orientation = newConfig.orientation
        night = nextNight
        OutsideLook.redrawWidgets(this)
    }

    override fun onCreate() {
        super.onCreate()
        orientation = resources.configuration.orientation
        night = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        AppCrashReporter.initialize(this)
        MainThreadWatchdog.start()
        // audio_service creates the cached engine before a FlutterFragment can
        // supply shell args, including when playback starts without an Activity.
        AudioServicePlugin.setFlutterEngineArguments(flutterRendererShellArgs())
        AudioServicePlugin.setFlutterEngineConfigurator(SharedEngineChannels::configure)
        AudioServicePlugin.setQueueArtResolver(CoverContentProvider.queueArtResolver(this))
        AudioServicePlugin.setPlaybackCapsuleObserver(OplusPlaybackCapsule)
        AudioServicePlugin.setResourceResolver { resource ->
            when (resource) {
                "mipmap/ic_launcher" -> R.mipmap.ic_launcher
                "drawable/ic_launcher_monochrome" -> R.drawable.ic_launcher_monochrome
                "drawable/ic_notification_mornye" -> R.drawable.ic_notification_mornye
                "drawable/ic_notification_airplay" -> R.drawable.ic_notification_airplay
                "drawable/ic_notification_star" -> R.drawable.ic_notification_star
                "drawable/ic_notification_star_filled" -> R.drawable.ic_notification_star_filled
                "drawable/ic_notification_shuffle" -> R.drawable.ic_notification_shuffle
                "drawable/ic_notification_shuffle_on" -> R.drawable.ic_notification_shuffle_on
                "drawable/ic_widget_previous" -> R.drawable.ic_widget_previous
                "drawable/ic_widget_next" -> R.drawable.ic_widget_next
                "drawable/ic_widget_play" -> R.drawable.ic_widget_play
                "drawable/ic_widget_pause" -> R.drawable.ic_widget_pause
                else -> 0
            }
        }
    }
}
