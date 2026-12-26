package com.zarz.mornye

import android.app.ActivityManager
import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Switches the launcher entry between the [AppIcons] aliases. Android removes a task whose
 * starting alias is disabled, so such a switch waits until the person has left the app.
 */
internal class AppIconSwitcher(private val context: Context) {
    private val packageManager = context.packageManager
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Adaptive icons (Android 8) on a phone, tablet or computer; never a TV. */
    val supported: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !isTelevision()

    /** The chosen icon; the brand icon where the choice is not offered. */
    fun desired(): String =
        if (supported) AppIcons.normalize(prefs.getString(KEY_ICON, null)) else AppIcons.BRAND

    fun choose(id: String) {
        prefs.edit().putString(KEY_ICON, AppIcons.normalize(id)).commit()
    }

    fun enabledAliases(): Set<String> = AppIcons.aliases.values.filterTo(mutableSetOf()) { alias ->
        when (packageManager.getComponentEnabledSetting(ComponentName(context, alias))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> AppIcons.enabledByDefault(alias)
            else -> false
        }
    }

    /** Whether the chosen icon is not yet the only launcher entry. */
    fun pending(): Boolean = enabledAliases() != setOf(AppIcons.aliasOf(desired()))

    /** Aliases this app's tasks were started from, including tasks kept in Recents. */
    private fun taskBases(): Set<String> = try {
        context.getSystemService(ActivityManager::class.java).appTasks.mapNotNullTo(mutableSetOf()) {
            try {
                it.taskInfo?.baseIntent?.component?.className
            } catch (_: Exception) {
                null
            }
        }
    } catch (_: Exception) {
        // Unknown tasks are treated as all of them: nothing is disabled now.
        AppIcons.aliases.values.toSet()
    }

    /** Protect running tasks unless the person has left the app. */
    fun reconcile(beforeTaskRemoval: (() -> Unit)? = null): AppIcons.Plan {
        val plan = AppIcons.planForTasks(enabledAliases(), desired(), ::taskBases, beforeTaskRemoval)
        if (plan.isEmpty) return plan
        try {
            apply(plan)
            AppShortcuts.refresh(context)
        } catch (error: Exception) {
            android.util.Log.w(TAG, "Could not switch the app icon", error)
        }
        return plan
    }

    private fun apply(plan: AppIcons.Plan) {
        fun state(alias: String, enable: Boolean) = when {
            // Default states keep the brand icon's setup as a fresh install has it.
            enable && AppIcons.enabledByDefault(alias) -> PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            enable -> PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            AppIcons.enabledByDefault(alias) -> PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            else -> PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        }
        val changes = plan.enable.map { it to state(it, true) } + plan.disable.map { it to state(it, false) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // One atomic change, so a launcher never sees two entries or none.
            packageManager.setComponentEnabledSettings(changes.map { (alias, state) ->
                PackageManager.ComponentEnabledSetting(
                    ComponentName(context, alias),
                    state,
                    PackageManager.DONT_KILL_APP,
                )
            })
        } else {
            // Enabling first: an interrupted switch leaves two entries, never none.
            for ((alias, state) in changes) {
                packageManager.setComponentEnabledSetting(
                    ComponentName(context, alias),
                    state,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    private fun isTelevision(): Boolean =
        context.resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK ==
            Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION)

    companion object {
        private const val TAG = "AppIconSwitcher"
        private const val PREFS = "app_icon"
        private const val KEY_ICON = "icon"
    }
}

internal fun MainActivity.registerAppIconChannel(messenger: BinaryMessenger) {
    val switcher = AppIconSwitcher(applicationContext)
    appIconChannel = MethodChannel(messenger, "com.zarz.mornye/app_icon").also { channel ->
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(appIconState(switcher))
                "choose" -> {
                    if (!switcher.supported) {
                        result.success(appIconState(switcher))
                    } else {
                        switcher.choose(call.arguments as? String ?: AppIcons.BRAND)
                        // At once only where no task depends on the old entry.
                        switcher.reconcile()
                        setOpeningTheme(switcher.desired())
                        result.success(appIconState(switcher))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}

private fun appIconState(switcher: AppIconSwitcher): Map<String, Any> = mapOf(
    "supported" to switcher.supported,
    "icon" to switcher.desired(),
    "applied" to !switcher.pending(),
    "opening" to OpeningTheme.iconShown(switcher.desired()),
)

/** On start: brings back a launcher entry and drops strays that no task depends on. */
internal fun MainActivity.repairAppIcon() {
    try {
        val switcher = AppIconSwitcher(applicationContext)
        switcher.reconcile()
        setOpeningTheme(switcher.desired())
    } catch (error: Exception) {
        android.util.Log.w("AppIconSwitcher", "Could not check the app icon", error)
    }
}

/** On stop: switches the icon once the person has left for the home screen or another app. */
internal fun MainActivity.applyAppIconAfterLeaving() {
    // Disabling the current alias removes the task, including the Link service
    // that stops with it. Leave the icon pending until Link is no longer in use.
    if (isChangingConfigurations || LinkConnectionService.requested) return
    try {
        val switcher = AppIconSwitcher(applicationContext)
        if (!switcher.pending() || !leftTheApp()) return
        switcher.reconcile {
            // The task removal that follows is not the person clearing Recents.
            appIconChannel?.invokeMethod("taskRemovalAhead", null)
        }
    } catch (error: Exception) {
        android.util.Log.w("AppIconSwitcher", "Could not switch the app icon", error)
    }
}

// The screen is on and unlocked, and no picker or browser tab of another app
// sits on top of this task.
private fun MainActivity.leftTheApp(): Boolean {
    val power = getSystemService(PowerManager::class.java)
    val keyguard = getSystemService(KeyguardManager::class.java)
    if (power?.isInteractive != true || keyguard?.isKeyguardLocked != false) return false
    val task = getSystemService(ActivityManager::class.java).appTasks
        .mapNotNull { it.taskInfo }
        .firstOrNull { taskIdOf(it) == taskId } ?: return false
    return task.topActivity?.packageName == packageName
}

private fun taskIdOf(info: ActivityManager.RecentTaskInfo): Int =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info.taskId else @Suppress("DEPRECATION") info.persistentId
