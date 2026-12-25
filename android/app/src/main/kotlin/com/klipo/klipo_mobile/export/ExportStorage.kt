package com.klipo.klipo_mobile.export

import android.content.Context
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import com.klipo.klipo_mobile.engine.EngineClip

/** Disk space checks of the export. */
internal object ExportStorage {
    private const val SAFETY_MARGIN_BYTES = 64.0 * 1024 * 1024

    /** Pictures are encoded at 8 Mbit/s: one byte per microsecond. */
    private const val PICTURE_BYTES_PER_US = 1.0

    /** Mixed sound, at most 256 kbit/s. */
    private const val AUDIO_BYTES_PER_US = 256_000.0 / 8 / 1_000_000

    fun clearTemp(context: Context) {
        ExportOutput.tempDirectory(context).deleteRecursively()
    }

    /**
     * Whether [copies] of the output fit on the disk. Each video clip is
     * estimated at its source's bytes per second over its length on the
     * timeline (speed included), pictures at the picture bitrate, plus the
     * mixed sound and 20% for re-encoding; a reduced output ([pixelRatio],
     * output pixels over native pixels) scales the video bytes, as the encoder
     * does with the bitrate. The cache directory is checked only when a
     * temporary copy is made ([copies] above one). Computed in doubles: large
     * files times long durations would overflow a Long.
     */
    fun hasRoomFor(
        context: Context,
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        sourceDurationsUs: Map<String, Long>,
        copies: Int,
        pixelRatio: Double = 1.0,
    ): Boolean {
        val videoBytes = clips.sumOf { clip ->
            if (clip.isImage) return@sumOf PICTURE_BYTES_PER_US * clip.durationUs
            val sourceBytes = sizeOf(context, clip.sourceUri).toDouble()
            val sourceDurationUs = sourceDurationsUs[clip.sourceUri] ?: 0L
            if (sourceDurationUs <= 0) sourceBytes else sourceBytes / sourceDurationUs * clip.durationUs
        }
        val soundBytes = if (audios.isEmpty()) 0.0 else AUDIO_BYTES_PER_US * clips.sumOf { it.durationUs }
        val needed = (videoBytes * pixelRatio.coerceIn(0.0, 1.0) + soundBytes) * 1.2 * copies + SAFETY_MARGIN_BYTES
        val volumes = if (copies > 1) {
            listOf(context.cacheDir, Environment.getExternalStorageDirectory())
        } else {
            listOf(Environment.getExternalStorageDirectory())
        }
        return volumes.all { StatFs(it.path).availableBytes.toDouble() >= needed }
    }

    private fun sizeOf(context: Context, uri: String): Long =
        runCatching {
            context.contentResolver.openAssetFileDescriptor(Uri.parse(uri), "r")?.use { it.length }
        }.getOrNull()?.takeIf { it > 0 } ?: 0L
}
