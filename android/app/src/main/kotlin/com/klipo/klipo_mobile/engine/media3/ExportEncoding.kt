package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ExportQuality

/** The frame-rate and bitrate rules of a re-encoded export. */
internal object ExportEncoding {
    /** Never below this, whatever the source or the quality. */
    const val MIN_BITRATE = 1_000_000

    /** Highest bitrate the quality levels scale up to; a source above it keeps its own. */
    const val MAX_BITRATE = 80_000_000

    /** Slack for sources that report 29.97 or 59.94 for a 30 or 60 limit, and for rounding of VFR files. */
    private const val FRAME_RATE_TOLERANCE = 1f

    /**
     * Frames per second a clip reaches on the timeline: its source's rate at its fastest speed. 0 when the
     * source's rate is unknown (no frames are then dropped).
     */
    fun timelineFrameRate(sourceFrameRate: Float, maxSpeed: Float): Float =
        if (sourceFrameRate <= 0f) 0f else sourceFrameRate * maxOf(maxSpeed, 1f)

    /** Whether any of [frameRates] is above the [limit] (30 or 60), so frames must be dropped. */
    fun needsFrameDrop(frameRates: List<Float>, limit: Int): Boolean =
        frameRates.any { it > limit + FRAME_RATE_TOLERANCE }

    /**
     * Video bitrate: the source's, scaled by the output size ([pixelRatio]), by the share of its frames that
     * are kept at the [limit] (a 60 fps source at 30 keeps half), and by the [quality] level, never below
     * [MIN_BITRATE]. The recommended level is the base rule and is never capped; Low and High stay within
     * [MAX_BITRATE] (or the recommended bitrate when that is already above it).
     */
    fun bitrate(sourceBitrate: Int, sourceFrameRate: Float, pixelRatio: Double, quality: ExportQuality, limit: Int): Int {
        val keptShare = if (sourceFrameRate > limit + FRAME_RATE_TOLERANCE) limit / sourceFrameRate.toDouble() else 1.0
        val recommended = maxOf((sourceBitrate * pixelRatio * keptShare).toInt(), MIN_BITRATE)
        if (quality == ExportQuality.RECOMMENDED) return recommended
        val scaled = (recommended * quality.factor).toInt().coerceAtMost(maxOf(MAX_BITRATE, recommended))
        return maxOf(scaled, MIN_BITRATE)
    }

    /** What the [estimate] needs to know of each clip's source. */
    data class Source(val bitrate: Int, val frameRate: Float, val isImage: Boolean)

    /**
     * Sources that set an export's size and bitrate: the videos, or the pictures when there are only
     * pictures. Shared by the export job and the [estimate] so both pick the same one.
     */
    fun <T> mainSources(sources: List<T>, isImage: (T) -> Boolean): List<T> =
        sources.filterNot(isImage).ifEmpty { sources }

    /**
     * Bitrate of each quality level (in [ExportQuality] order) the export of these clips will use: the
     * [bitrate] rule on the main source with the highest bitrate, as the export job does. All zeros
     * without clips.
     */
    fun estimate(sources: List<Source>, pixelRatio: Double, limit: Int): List<Int> {
        val main = mainSources(sources) { it.isImage }.maxByOrNull { it.bitrate }
        return ExportQuality.entries.map { quality ->
            if (main == null) 0 else bitrate(main.bitrate, main.frameRate, pixelRatio, quality, limit)
        }
    }
}
