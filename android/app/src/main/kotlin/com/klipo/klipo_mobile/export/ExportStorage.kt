package com.klipo.klipo_mobile.export

import android.content.Context
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import com.klipo.klipo_mobile.engine.EngineClip

/** Disk space checks of the export. */
internal object ExportStorage {
    private const val SAFETY_MARGIN_BYTES = 64L * 1024 * 1024

    fun clearTemp(context: Context) {
        ExportOutput.tempDirectory(context).deleteRecursively()
    }

    /**
     * Whether [copies] of the output fit on the disk. The output is estimated
     * from the share of each source used, plus 20% for re-encoding at no less
     * than the source bitrate.
     */
    fun hasRoomFor(
        context: Context,
        clips: List<EngineClip>,
        sourceDurationsUs: Map<String, Long>,
        copies: Int,
    ): Boolean {
        val outputBytes = clips.sumOf { clip ->
            val sourceBytes = sizeOf(context, clip.sourceUri)
            val sourceDurationUs = sourceDurationsUs[clip.sourceUri] ?: 0L
            if (sourceDurationUs <= 0) sourceBytes else sourceBytes * (clip.endUs - clip.startUs) / sourceDurationUs
        } * 12 / 10
        val needed = outputBytes * copies + SAFETY_MARGIN_BYTES
        val volumes = listOf(context.cacheDir, Environment.getExternalStorageDirectory())
        return volumes.all { StatFs(it.path).availableBytes >= needed }
    }

    private fun sizeOf(context: Context, uri: String): Long =
        runCatching {
            context.contentResolver.openAssetFileDescriptor(Uri.parse(uri), "r")?.use { it.length }
        }.getOrNull()?.takeIf { it > 0 } ?: 0L
}
