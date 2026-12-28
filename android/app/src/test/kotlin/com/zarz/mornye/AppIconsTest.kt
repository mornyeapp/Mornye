package com.zarz.mornye

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

class AppIconsTest {
    private val brand = "com.zarz.mornye.MainActivity"
    private val green = "com.zarz.mornye.AppIconGreen"
    private val blue = "com.zarz.mornye.AppIconBlue"

    @Test
    fun ordinaryLaunchAndRepairWithoutAnIconSkipTheTaskQuery() {
        val unexpected = { error("Unnecessary task query") }
        assertTrue(AppIcons.planForTasks(setOf(brand), null, unexpected).isEmpty)
        assertTrue(AppIcons.planForTasks(setOf(green), "green", unexpected).isEmpty)
        assertEquals(setOf(blue), AppIcons.planForTasks(emptySet(), "blue", unexpected).enable)
    }

    @Test
    fun switchingConsultsTasksOnceAndWarnsOnlyWhenLeavingWithAHeldAlias() {
        var queries = 0
        var removals = 0
        val tasks = {
            queries++
            setOf(brand)
        }
        val enabled = setOf(brand, blue)
        val open = AppIcons.planForTasks(enabled, "green", tasks)
        assertEquals(setOf(blue), open.disable)
        assertTrue(open.enable.isEmpty())
        assertEquals(1, queries)
        val leaving = AppIcons.planForTasks(enabled, "green", tasks) { removals++ }
        assertEquals(enabled, leaving.disable)
        assertEquals(setOf(green), leaving.enable)
        assertEquals(2, queries)
        assertEquals(1, removals)
        AppIcons.planForTasks(setOf(blue), "green", tasks) { removals++ }
        assertEquals(1, removals)
    }

    @Test
    fun aTaskRemovedByANewIconIsNotAPersonClearingRecents() {
        assertTrue(AppIcons.removedWithEntry(brand, setOf(green)))
        assertFalse(AppIcons.removedWithEntry(brand, setOf(brand)))
        // Android keeps this task, so only the person can have cleared it.
        assertFalse(AppIcons.removedWithEntry(blue, setOf(green)))
        assertFalse(AppIcons.removedWithEntry("com.zarz.mornye.MornyeActivity", setOf(green)))
        assertFalse(AppIcons.removedWithEntry(null, setOf(green)))
        // Android would otherwise end Link before the service can tell them apart.
        val link = parse(file("src/main/AndroidManifest.xml")).getElementsByTagName("service")
            .elements().single { it.name() == ".LinkConnectionService" }
        assertFalse(link.hasAttribute("android:stopWithTask"))
    }

    @Test
    fun releasesDoNotRunTheIconGeneratorThatReplacesEveryChoice() {
        val workflow = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { File(it, ".github/workflows/release.yml") }
            .first { it.isFile }
        assertFalse(workflow.readText().contains("run flutter_launcher_icons"))
    }

    @Test
    fun brandKeepsTheOldLauncherName() {
        assertEquals(10, AppIcons.aliases.size)
        assertEquals(brand, AppIcons.aliasOf(AppIcons.BRAND))
        assertEquals(brand, AppIcons.aliasOf(null))
        assertEquals(brand, AppIcons.aliasOf("unknown"))
        assertEquals(green, AppIcons.aliasOf("green"))
        assertTrue(AppIcons.enabledByDefault(brand))
        assertFalse(AppIcons.enabledByDefault(green))
    }

    @Test
    fun switchingEnablesTheNewEntryAndDropsTheOld() {
        val plan = AppIcons.plan(setOf(brand), "green")
        assertEquals(setOf(green), plan.enable)
        assertEquals(setOf(brand), plan.disable)
        assertTrue(AppIcons.plan(setOf(green), "green").isEmpty)
    }

    @Test
    fun aTaskStartedFromTheOldEntryHoldsTheSwitch() {
        assertTrue(AppIcons.plan(setOf(brand), "green", held = setOf(brand)).isEmpty)
        // A held entry stays; another stray one goes at once.
        val plan = AppIcons.plan(setOf(brand, blue, green), "green", held = setOf(brand))
        assertEquals(emptySet<String>(), plan.enable)
        assertEquals(setOf(blue), plan.disable)
    }

    @Test
    fun repairBringsBackAnEntryAndDropsStrays() {
        assertEquals(setOf(brand), AppIcons.plan(emptySet(), null).enable)
        assertEquals(setOf(blue), AppIcons.plan(emptySet(), "blue", held = setOf(blue)).enable)
        val interrupted = AppIcons.plan(setOf(brand, green), "green")
        assertEquals(emptySet<String>(), interrupted.enable)
        assertEquals(setOf(brand), interrupted.disable)
    }

    @Test
    fun everyPlanKeepsAnEntryAndEndsWithOne() {
        val all = AppIcons.aliases.values.toList()
        for (mask in 0 until (1 shl all.size)) {
            val enabled = all.filterIndexed { index, _ -> mask and (1 shl index) != 0 }.toSet()
            for (id in AppIcons.aliases.keys) {
                for (held in listOf(emptySet(), setOf(brand), all.toSet())) {
                    val plan = AppIcons.plan(enabled, id, held)
                    val after = enabled + plan.enable - plan.disable
                    assertTrue("no entry after $plan from $enabled", after.isNotEmpty())
                    assertTrue(plan.disable.none { it in held })
                    if (held.isEmpty()) assertEquals(setOf(AppIcons.aliasOf(id)), after)
                }
            }
        }
    }

    @Test
    fun manifestDeclaresOneLauncherAliasPerIcon() {
        val manifest = parse(file("src/main/AndroidManifest.xml"))
        val activities = manifest.getElementsByTagName("activity").elements()
        assertTrue(
            "only aliases may carry the launcher category",
            activities.none { it.categories().contains(LAUNCHER) },
        )
        assertTrue(activities.any { it.name() == ".MornyeActivity" })
        val aliases = manifest.getElementsByTagName("activity-alias").elements()
            .associateBy { "com.zarz.mornye" + it.name() }
        assertEquals(AppIcons.aliases.values.toSet(), aliases.keys)
        for ((id, alias) in AppIcons.aliases) {
            val element = aliases.getValue(alias)
            val isBrand = id == AppIcons.BRAND
            assertEquals(".MornyeActivity", element.getAttribute("android:targetActivity"))
            assertTrue(element.categories().contains(LAUNCHER))
            assertEquals(isBrand, element.categories().contains(LEANBACK))
            assertEquals(isBrand, element.getAttribute("android:enabled") != "false")
            assertTrue(
                "$alias needs Flutter's NormalTheme",
                element.getElementsByTagName("meta-data").elements().any {
                    it.getAttribute("android:name") == "io.flutter.embedding.android.NormalTheme"
                },
            )
            if (!isBrand) {
                assertEquals("@mipmap/app_icon_$id", element.getAttribute("android:icon"))
                val icon = file("src/main/res/mipmap-anydpi-v26/app_icon_$id.xml").readText()
                assertTrue("$id keeps the themed layer", icon.contains("<monochrome>"))
                if (id == "holiday") {
                    // A drawing with its own colors, in two layers.
                    for (layer in listOf("background", "foreground")) {
                        assertTrue(icon.contains("@drawable/app_icon_holiday_$layer"))
                        parse(file("src/main/res/drawable/app_icon_holiday_$layer.xml"))
                    }
                } else {
                    assertTrue(icon.contains("@color/app_icon_${id}_mark"))
                }
            }
        }
    }

    @Test
    fun explicitIntentsNameTheActivityNotAnAlias() {
        val sources = file("src/main/kotlin").walkTopDown().filter { it.extension == "kt" }
        for (source in sources) {
            assertFalse(
                "${source.name} opens the app through the brand alias",
                source.readText().contains("MainActivity::class.java"),
            )
        }
    }

    private fun Element.name() = getAttribute("android:name")

    private fun Element.categories() = getElementsByTagName("category").elements().map { it.name() }

    private fun org.w3c.dom.NodeList.elements() = (0 until length).map { item(it) as Element }

    private fun parse(file: File) = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)

    private fun file(relative: String): File =
        listOf(File(relative), File("app/$relative"), File("android/app/$relative"))
            .firstOrNull { it.exists() }
            ?: throw AssertionError("$relative not found from ${File("").absolutePath}")

    private companion object {
        const val LAUNCHER = "android.intent.category.LAUNCHER"
        const val LEANBACK = "android.intent.category.LEANBACK_LAUNCHER"
    }
}
