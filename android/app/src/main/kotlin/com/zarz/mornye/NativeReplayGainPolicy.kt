package com.zarz.mornye

/**
 * Pure album ReplayGain completion policy used by DownloadService.
 */
internal object NativeReplayGainPolicy {
    private val blockingStatuses = setOf(
        "failed",
        "skipped",
        "queued",
        "preparing",
        "downloading",
        "finalizing",
    )
    private val pendingStatuses = setOf("queued", "preparing", "downloading", "finalizing")

    fun eligibleEntryIndexes(
        entryAlbumKeys: List<String>,
        statuses: Map<String, String>,
        requestAlbumKeys: Map<String, String>,
    ): List<Int> {
        val blockedKeys = mutableSetOf<String>()
        val expectedCompletedByKey = mutableMapOf<String, Int>()
        for ((itemId, albumKey) in requestAlbumKeys) {
            when (statuses[itemId]) {
                "completed" -> {
                    expectedCompletedByKey[albumKey] =
                        (expectedCompletedByKey[albumKey] ?: 0) + 1
                }
                in blockingStatuses -> blockedKeys.add(albumKey)
            }
        }

        val indexesByKey = entryAlbumKeys.indices.groupBy { entryAlbumKeys[it] }
        val eligible = mutableListOf<Int>()
        for ((albumKey, indexes) in indexesByKey) {
            if (
                albumKey.isBlank() ||
                albumKey in blockedKeys ||
                indexes.size <= 1
            ) {
                continue
            }
            val expected = expectedCompletedByKey[albumKey] ?: continue
            if (indexes.size == expected) {
                eligible.addAll(indexes)
            }
        }
        return eligible
    }

    /** [eligible] without the albums whose gain is in as many songs already. */
    fun unwrittenEntryIndexes(
        eligible: List<Int>,
        entryAlbumKeys: List<String>,
        writtenSongs: Map<String, Int>,
    ): List<Int> {
        val songs = eligible.groupingBy { entryAlbumKeys[it] }.eachCount()
        return eligible.filter {
            val key = entryAlbumKeys[it]
            writtenSongs[key] != songs[key]
        }
    }

    fun hasPendingWork(statuses: Map<String, String>): Boolean =
        statuses.values.any { it in pendingStatuses }
}
