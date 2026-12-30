package com.zarz.mornye

import android.content.Context
import android.util.Log
import com.zarz.mornye.SafDownloadHandler.mimeTypeForExt
import com.zarz.mornye.NativeFinalizationPolicy.applyQualityVariantFilenameLabel
import com.zarz.mornye.NativeFinalizationPolicy.removeQualityVariantStagingLabel
import org.json.JSONObject
import java.io.File

internal fun NativeDownloadFinalizer.promoteStagedSafOutputIfNeeded(
    context: Context,
    input: NativeDownloadFinalizer.FinalizeInput,
    state: NativeDownloadFinalizer.FinalizeState,
) {
    if (!state.filePath.startsWith("content://")) return
    if (!input.result.optBoolean("saf_staged_output", false)) return
    val stagedName = input.result.optString("saf_staged_file_name", "").trim()
    if (stagedName.isNotEmpty() && state.fileName != stagedName) return

    val localInput = materializeForFFmpeg(context, input, state)
    try {
        replaceStatePath(context, input, state, localInput, deleteOld = true)
    } finally {
        File(localInput).delete()
    }
}

internal fun NativeDownloadFinalizer.isDeferredSafPublish(input: NativeDownloadFinalizer.FinalizeInput): Boolean {
    return input.request.optBoolean("defer_saf_publish", false) &&
        input.result.optBoolean("saf_deferred_publish", false)
}

internal fun NativeDownloadFinalizer.isDeferredSafRequest(input: NativeDownloadFinalizer.FinalizeInput): Boolean {
    return input.request.optString("storage_mode", "") == "saf" &&
        input.request.optBoolean("defer_saf_publish", false)
}

internal fun NativeDownloadFinalizer.publishDeferredSafOutput(
    context: Context,
    input: NativeDownloadFinalizer.FinalizeInput,
    state: NativeDownloadFinalizer.FinalizeState,
) {
    if (!isDeferredSafPublish(input)) return
    if (state.filePath.startsWith("content://")) return

    val outputFile = File(state.filePath)
    if (!outputFile.exists() || outputFile.length() <= 0L) {
        throw IllegalStateException("deferred SAF output missing or empty")
    }

    val finalName = desiredFileName(input, state, outputFile.extension)
    val treeUri = input.result.optString("saf_tree_uri", "")
        .ifBlank { input.request.optString("saf_tree_uri", "") }
    val relativeDir = input.result.optString("saf_relative_dir", "")
        .ifBlank { input.request.optString("saf_relative_dir", "") }
    val mimeType = mimeTypeForExt(outputFile.extension)
    val preserveQualityVariant = input.request.optBoolean("allow_quality_variant", false)
    val qualityLabel = qualityVariantFilenameLabel(state).orEmpty()
    val collisionOnly = preserveQualityVariant &&
        input.request.optBoolean("quality_variant_collision_only", false)
    val stagingLabel = input.request.optString("quality_variant", "").trim()

    var alreadyExists = false
    val published = when {
        collisionOnly -> {
            // Keep the request's staging label, but check both names against
            // the finished file's extension, even after fallback or conversion.
            val logicalName = input.request.optString("saf_file_name", "")
                .takeIf { it.isNotBlank() }
                ?.let { SafDownloadHandler.forceFilenameExt(it, outputFile.extension) }
                ?: finalName
            val variantName = if (qualityLabel.isNotEmpty()) {
                applyQualityVariantFilenameLabel(logicalName, stagingLabel, qualityLabel)
            } else {
                finalName
            }
            SafDownloadHandler.writeFileToSafCollisionAware(
                context = context,
                treeUriStr = treeUri,
                relativeDir = relativeDir,
                cleanFileName = removeQualityVariantStagingLabel(logicalName, stagingLabel),
                variantFileName = variantName,
                mimeType = mimeType,
                srcPath = outputFile.absolutePath,
                preservedSuffix = qualityLabel,
            )
        }
        preserveQualityVariant -> SafDownloadHandler.writeFileToSafUnique(
            context = context,
            treeUriStr = treeUri,
            relativeDir = relativeDir,
            fileName = finalName,
            mimeType = mimeType,
            srcPath = outputFile.absolutePath,
            preservedSuffix = qualityLabel,
        )
        else -> SafDownloadHandler.writeFileToSafIfAbsent(
            context = context,
            treeUriStr = treeUri,
            relativeDir = relativeDir,
            fileName = finalName,
            mimeType = mimeType,
            srcPath = outputFile.absolutePath,
        )?.let { result ->
            alreadyExists = result.alreadyExists
            SafDownloadHandler.UniqueWriteResult(result.uri, result.fileName, result.publishTimingsMs)
        }
    } ?: throw IllegalStateException("failed to publish deferred SAF output")
    val newUri = published.uri
    val publishedName = published.fileName
    input.result.put("publish_timings_ms", JSONObject(published.publishTimingsMs))
    Log.d(TAG, "SAF publish timings (ms): ${published.publishTimingsMs}")

    outputFile.delete()
    state.filePath = newUri
    state.fileName = publishedName
    input.result.put("file_path", newUri)
    input.result.put("file_name", publishedName)
    if (alreadyExists) {
        input.result.put("already_exists", true)
        input.result.put("message", "File already exists")
        input.result.put("publish_collision_existing", true)
    }
    input.result.optJSONObject("replaygain")?.let { replayGain ->
        replayGain.put("file_path", newUri)
        replayGain.put("file_name", publishedName)
    }
    if (state.pendingExternalLrc != null) {
        state.pendingExternalLrcFileName = "${publishedName.replace(Regex("\\.[^.]+$"), "")}.lrc"
    }
    input.result.put("saf_deferred_published", true)
    publishPendingDeferredExternalLrc(context, input, state)
}

internal fun NativeDownloadFinalizer.publishPendingDeferredExternalLrc(
    context: Context,
    input: NativeDownloadFinalizer.FinalizeInput,
    state: NativeDownloadFinalizer.FinalizeState,
) {
    val lrc = state.pendingExternalLrc ?: return
    val fileName = state.pendingExternalLrcFileName ?: return
    val treeUri = input.result.optString("saf_tree_uri", "")
        .ifBlank { input.request.optString("saf_tree_uri", "") }
    val relativeDir = input.result.optString("saf_relative_dir", "")
        .ifBlank { input.request.optString("saf_relative_dir", "") }
    val temp = File(context.cacheDir, "native_lrc_${System.nanoTime()}.lrc")
    try {
        temp.writeText(lrc)
        val newUri = SafDownloadHandler.writeFileToSaf(
            context = context,
            treeUriStr = treeUri,
            relativeDir = relativeDir,
            fileName = fileName,
            mimeType = "application/octet-stream",
            srcPath = temp.absolutePath,
        )
        if (newUri == null) {
            Log.w(TAG, "Failed to publish deferred external LRC: $fileName")
        } else {
            state.externalLrcWritten = true
        }
    } catch (e: Exception) {
        Log.w(TAG, "Failed to publish deferred external LRC: ${e.message}")
    } finally {
        temp.delete()
        state.pendingExternalLrc = null
        state.pendingExternalLrcFileName = null
    }
}
