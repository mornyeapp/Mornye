package com.zarz.mornye

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ObjectAnimator
import android.os.Build
import android.view.View
import androidx.annotation.RequiresApi

/**
 * The splash screen in the launcher icon's colors (values/opening.xml). Android remembers the
 * theme for the next start from version 12; older versions always show the brand one.
 */
internal object OpeningTheme {
    /** The holiday icon has the brand's colors. */
    val themes: Map<String, Int> = mapOf(
        "green" to R.style.LaunchTheme_Green,
        "purple" to R.style.LaunchTheme_Purple,
        "blue" to R.style.LaunchTheme_Blue,
        "red" to R.style.LaunchTheme_Red,
        "orange" to R.style.LaunchTheme_Orange,
        "pink" to R.style.LaunchTheme_Pink,
        "ink" to R.style.LaunchTheme_Ink,
        "white" to R.style.LaunchTheme_White,
    )

    fun themeOf(icon: String): Int = themes[icon] ?: R.style.LaunchTheme

    /** The icon whose colors the next start shows, for the Flutter side to go on in. */
    fun iconShown(icon: String): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && icon in themes) icon else AppIcons.BRAND
}

internal fun MainActivity.setOpeningTheme(icon: String) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
    splashScreen.setSplashScreenTheme(OpeningTheme.themeOf(icon))
}

/**
 * Takes the splash screen away: from the page of an app that still [runs], else from Flutter's
 * first frame, which looks the same.
 */
internal fun MainActivity.handOverOpening(runs: Boolean) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) fadeSplashScreen(runs) else openingShown()
}

/** Tells the Flutter side that nothing of the system covers it any longer. */
private fun MainActivity.openingShown() {
    appIconChannel?.invokeMethod("openingShown", null)
}

@RequiresApi(Build.VERSION_CODES.S)
private fun MainActivity.fadeSplashScreen(runs: Boolean) {
    val length = if (runs) 220L else 90L
    splashScreen.setOnExitAnimationListener { view ->
        // On Flutter's own field only the mark fades: a second field over it dims both marks.
        if (!runs) view.background = null
        openingShown()
        var gone = false
        val remove = Runnable {
            if (!gone) {
                gone = true
                view.remove()
            }
        }
        ObjectAnimator.ofFloat(view, View.ALPHA, 1f, 0f).apply {
            duration = length
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) = remove.run()
            })
            start()
        }
        // Should the animation never end, as with the window hidden.
        view.postDelayed(remove, length + 400)
    }
}
