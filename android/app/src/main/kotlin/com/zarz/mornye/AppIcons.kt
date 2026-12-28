package com.zarz.mornye

/**
 * The launcher icon choice. Each icon is an activity alias of MornyeActivity
 * with a launcher entry; exactly one is enabled. Ids match lib/models/app_icon.dart.
 */
internal object AppIcons {
    const val BRAND = "brand"

    /** Icon id to alias class name. The brand alias keeps the old activity name. */
    val aliases: Map<String, String> = linkedMapOf(
        BRAND to "com.zarz.mornye.MainActivity",
        "green" to "com.zarz.mornye.AppIconGreen",
        "purple" to "com.zarz.mornye.AppIconPurple",
        "blue" to "com.zarz.mornye.AppIconBlue",
        "red" to "com.zarz.mornye.AppIconRed",
        "orange" to "com.zarz.mornye.AppIconOrange",
        "pink" to "com.zarz.mornye.AppIconPink",
        "ink" to "com.zarz.mornye.AppIconInk",
        "white" to "com.zarz.mornye.AppIconWhite",
        "holiday" to "com.zarz.mornye.AppIconHoliday",
    )

    /** Only the brand alias is enabled in the manifest. */
    fun enabledByDefault(alias: String): Boolean = alias == aliases.getValue(BRAND)

    fun normalize(id: String?): String = if (id != null && id in aliases) id else BRAND

    fun aliasOf(id: String?): String = aliases.getValue(normalize(id))

    /**
     * Whether a new icon removed the task started from [base], not the person. Android does so
     * for an explicitly disabled entry, the brand's; the others return to their default state.
     */
    fun removedWithEntry(base: String?, enabled: Set<String>): Boolean =
        base == aliases.getValue(BRAND) && base !in enabled

    data class Plan(val enable: Set<String>, val disable: Set<String>) {
        val isEmpty: Boolean get() = enable.isEmpty() && disable.isEmpty()
    }

    /**
     * Query Android's tasks only when a launcher entry might be disabled.
     * While the app is open every task is protected. On leaving, the caller
     * supplies a callback to announce an impending task removal.
     */
    fun planForTasks(
        enabled: Set<String>,
        desired: String?,
        taskBases: () -> Set<String>,
        beforeTaskRemoval: (() -> Unit)? = null,
    ): Plan {
        val changes = plan(enabled, desired)
        if (changes.disable.isEmpty()) return changes
        val held = taskBases()
        if (beforeTaskRemoval == null) return plan(enabled, desired, held)
        if (changes.disable.any { it in held }) beforeTaskRemoval()
        return changes
    }

    /**
     * The changes that make [desired] the only launcher entry. Aliases in [held] would close
     * their task, so they and the new entry wait; with none enabled, the chosen one comes back.
     */
    fun plan(enabled: Set<String>, desired: String?, held: Set<String> = emptySet()): Plan {
        val target = aliasOf(desired)
        if (enabled.isEmpty()) return Plan(setOf(target), emptySet())
        val disable = enabled - target
        val blocked = disable intersect held
        if (blocked.isNotEmpty()) return Plan(emptySet(), disable - blocked)
        return Plan(if (target in enabled) emptySet() else setOf(target), disable)
    }
}
