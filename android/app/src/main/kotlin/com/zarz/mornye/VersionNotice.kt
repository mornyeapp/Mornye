package com.zarz.mornye

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Tells once that a new version is out while the app is closed. What to look
 * for and the words come from Dart, in the app's language (`versionCheck`).
 */
internal object VersionNotice {
    const val BUTTON_SKIP = "skip"
    private const val JOB_ID = 0x4D56
    private const val NOTICE_ID = 2
    private const val DAY_MS = 24 * 60 * 60 * 1000L
    private const val LINES = 3
    private const val KEY = "version_check"
    private const val KEY_SKIPPED = "skipped_version"
    private const val KEY_TOLD = "told_version"

    /** Looks once a day from now on; null [values] stop that. */
    fun configure(context: Context, values: Map<*, *>?) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        val text = values?.let { JSONObject(it).toString() }
        val saved = OutsideLook.preferences(context).getString(KEY, null)
        OutsideLook.preferences(context).edit().putString(KEY, text).apply()
        if (text == null) {
            scheduler.cancel(JOB_ID)
            return
        }
        // Scheduling again would start the day over with every visit.
        if (saved != null && scheduler.allPendingJobs.any { it.id == JOB_ID }) return
        scheduler.schedule(
            JobInfo.Builder(JOB_ID, ComponentName(context, VersionCheckService::class.java))
                .setPeriodic(DAY_MS)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build(),
        )
    }

    fun skipped(context: Context): String? = OutsideLook.preferences(context).getString(KEY_SKIPPED, null)

    /** Never tells of the version [link] is about again. */
    fun skip(context: Context, link: String) {
        val version = runCatching { JSONObject(link).optString("version") }.getOrNull().orEmpty()
        if (version.isNotEmpty()) OutsideLook.preferences(context).edit().putString(KEY_SKIPPED, version).apply()
    }

    /** The version the person already heard of in the app needs no notice. */
    fun told(context: Context, version: String) {
        OutsideLook.preferences(context).edit().putString(KEY_TOLD, version).apply()
    }

    fun check(context: Context) {
        val preferences = OutsideLook.preferences(context)
        val values = preferences.getString(KEY, null)?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return
        val release = newest(fetch(values.getString("url")), values.optString("channel")) ?: return
        val version = release.version
        if (!isNewer(version, values.optString("installed"))) return
        if (version == preferences.getString(KEY_SKIPPED, null) || version == preferences.getString(KEY_TOLD, null)) return
        told(context, version)
        val lines = release.lines
        OutsideNotices.show(
            context,
            mapOf(
                "id" to NOTICE_ID,
                "channel" to "app_updates",
                "title" to values.optString("title").replace("{version}", version),
                "text" to (lines.firstOrNull() ?: values.optString("text")),
                "lines" to lines,
                "mark" to OutsideNotices.VERSION + version,
                "link" to JSONObject().put("kind", "page").put("page", "update").put("version", version).toString(),
                "buttons" to listOf(
                    mapOf("id" to "download", "title" to values.optString("download")),
                    mapOf("id" to BUTTON_SKIP, "title" to values.optString("skip"), "opens" to false),
                ),
            ),
        )
    }

    private fun fetch(url: String): String {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 15_000
        connection.setRequestProperty("Accept", "application/vnd.github.v3+json")
        try {
            check(connection.responseCode == HttpURLConnection.HTTP_OK) { "Status ${connection.responseCode}" }
            return connection.inputStream.bufferedReader().use { it.readText() }
        } finally {
            connection.disconnect()
        }
    }

    internal class Release(val version: String, val lines: List<String>)

    /** The newest release of [channel] in the list [body], as UpdateChecker finds it in Dart. */
    internal fun newest(body: String, channel: String): Release? {
        val releases = JSONArray(body)
        for (index in 0 until releases.length()) {
            val release = releases.getJSONObject(index)
            if (channel != "preview" && release.optBoolean("prerelease")) continue
            val version = release.optString("tag_name").replaceFirst("v", "")
            return version.ifEmpty { null }?.let { Release(it, highlights(release.optString("body"))) }
        }
        return null
    }

    /** The first points of the release [notes]: the heading of each, or its first sentence. */
    internal fun highlights(notes: String): List<String> = notes.lineSequence()
        .map { it.trim() }
        .filter { it.startsWith("- ") || it.startsWith("* ") }
        .map { line ->
            val point = line.drop(2).trim().replace(Regex("""\[([^]]+)]\([^)]*\)"""), "$1")
            val heading = Regex("""^\*\*([^*]+?)(?::\*\*|\*\*:)""").find(point)?.groupValues?.get(1)
            (heading ?: point)
                .replace(Regex("[*`_]{1,3}"), "")
                .substringBefore(". ").removeSuffix(".")
        }
        .filter { it.isNotEmpty() }
        .take(LINES)
        .toList()

    /** Whether [latest] comes after [current]; previews of one version compare by their suffix. */
    internal fun isNewer(latest: String, current: String): Boolean {
        fun numbers(version: String): List<Int>? {
            return version.substringBefore('-').split('.').map { it.toIntOrNull() ?: return null }
        }
        val a = numbers(latest) ?: return false
        val b = numbers(current) ?: return false
        for (i in 0 until 3) {
            val order = a.getOrElse(i) { 0 }.compareTo(b.getOrElse(i) { 0 })
            if (order != 0) return order > 0
        }
        if ('-' !in current) return false
        if ('-' !in latest) return true
        val part = Regex("""\d+|[a-z]+""")
        fun suffix(version: String) = part.findAll(version.substringAfter('-').lowercase()).map { it.value }.toList()
        val own = suffix(current)
        suffix(latest).forEachIndexed { index, word ->
            val other = own.getOrNull(index) ?: return true
            val left = word.toIntOrNull()
            val right = other.toIntOrNull()
            val order = if (left != null && right != null) left.compareTo(right) else word.compareTo(other)
            if (order != 0) return order > 0
        }
        return false
    }
}

class VersionCheckService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        worker.execute {
            val failed = runCatching { VersionNotice.check(this) }
                .onFailure { Log.w("VersionNotice", "Could not look for a new version: ${it.message}") }
                .isFailure
            jobFinished(params, failed)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true

    private companion object {
        val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "mornye-version-check").apply { isDaemon = true }
        }
    }
}
