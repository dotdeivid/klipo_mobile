package com.klipo.klipo_mobile.export

import android.content.Context
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import android.util.Log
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
     * output pixels over native pixels) and the quality level ([qualityScale])
     * scale the video bytes, as the encoder does with the bitrate. The cache directory is checked only when a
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
        qualityScale: Double = 1.0,
    ): Boolean {
        val soundUs = soundDurationUs(clips, audios)
        val needed = neededBytes(videoBytes(context, clips, sourceDurationsUs), soundUs, pixelRatio, copies, qualityScale)
        return fits(context, needed, copies)
    }

    /**
     * Whether every output of a batch fits on the disk at once: the saved outputs add up ([outputs] holds each one's
     * pixel ratio and quality scale, as in [hasRoomFor]), plus one temporary copy of the biggest when [copies] is above
     * one. Checked before the first output, so a batch that cannot fit fails at once and not after its first outputs.
     */
    fun hasRoomForAll(
        context: Context,
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        sourceDurationsUs: Map<String, Long>,
        outputs: List<Pair<Double, Double>>,
        copies: Int,
    ): Boolean {
        if (outputs.isEmpty()) return true
        val video = videoBytes(context, clips, sourceDurationsUs)
        val soundUs = soundDurationUs(clips, audios)
        // Each estimate carries one margin: keep only one for the batch.
        val sizes = outputs.map { (ratio, quality) -> neededBytes(video, soundUs, ratio, 1, quality) - SAFETY_MARGIN_BYTES }
        val gallery = sizes.sum() + SAFETY_MARGIN_BYTES
        val temp = if (copies > 1) sizes.max() + SAFETY_MARGIN_BYTES else 0.0
        return availableOn(Environment.getExternalStorageDirectory()) >= gallery &&
            (copies <= 1 || availableOn(context.cacheDir) >= temp)
    }

    private fun videoBytes(context: Context, clips: List<EngineClip>, sourceDurationsUs: Map<String, Long>): Double =
        clips.sumOf { clip ->
            if (clip.isImage) return@sumOf PICTURE_BYTES_PER_US * clip.durationUs
            val sourceBytes = sizeOf(context, clip.sourceUri).toDouble()
            val sourceDurationUs = sourceDurationsUs[clip.sourceUri] ?: 0L
            if (sourceDurationUs <= 0) sourceBytes else sourceBytes / sourceDurationUs * clip.durationUs
        }

    /** Length of the mixed sound: the video's, or where the last audio ends when there is no video. */
    private fun soundDurationUs(clips: List<EngineClip>, audios: List<EngineClip>): Long = when {
        audios.isEmpty() -> 0L
        clips.isEmpty() -> audios.maxOf { it.timelineStartUs + it.durationUs }
        else -> clips.sumOf { it.durationUs }
    }

    private fun fits(context: Context, needed: Double, copies: Int): Boolean {
        val volumes = if (copies > 1) {
            listOf(context.cacheDir, Environment.getExternalStorageDirectory())
        } else {
            listOf(Environment.getExternalStorageDirectory())
        }
        return volumes.all { availableOn(it) >= needed }
    }

    private fun availableOn(directory: java.io.File): Double = StatFs(directory.path).availableBytes.toDouble()

    /**
     * Bytes to reserve: video (scaled by [pixelRatio]) plus mixed sound over [soundDurationUs] (0 without sound),
     * 20% for re-encoding, times [copies], plus a safety margin.
     */
    internal fun neededBytes(videoBytes: Double, soundDurationUs: Long, pixelRatio: Double, copies: Int, qualityScale: Double = 1.0): Double {
        val soundBytes = AUDIO_BYTES_PER_US * soundDurationUs
        return (videoBytes * pixelRatio.coerceIn(0.0, 1.0) * qualityScale + soundBytes) * 1.2 * copies + SAFETY_MARGIN_BYTES
    }

    private fun sizeOf(context: Context, uri: String): Long =
        runCatching {
            context.contentResolver.openAssetFileDescriptor(Uri.parse(uri), "r")?.use { it.length }
        }.onFailure { Log.w("ExportStorage", "Cannot read the size of $uri", it) }.getOrNull()?.takeIf { it > 0 } ?: 0L
}
