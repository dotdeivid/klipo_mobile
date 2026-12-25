package com.klipo.klipo_mobile.engine

import kotlin.math.roundToLong

/**
 * Maps timeline time to source time along a clip, following the steps Dart
 * computed (see the Dart `SpeedCurve`): the engine only executes them. Each
 * step plays at its constant speed from its start (source time from the start
 * of the clip) until the next one; the last runs to the end of the range. With
 * no steps the clip plays at the constant [speed].
 */
class SpeedCurve(
    private val sourceSpanUs: Long,
    private val speed: Float,
    private val steps: List<SpeedStep> = emptyList(),
) {
    /** Source time, from the clip's start, covered by [timelineUs]. */
    fun sourceAt(timelineUs: Long): Long {
        if (steps.isEmpty()) return if (speed == 1f) timelineUs else (timelineUs * speed.toDouble()).roundToLong()
        var remainingUs = timelineUs.toDouble().coerceAtLeast(0.0)
        for ((i, step) in steps.withIndex()) {
            val endUs = if (i + 1 < steps.size) steps[i + 1].startUs else sourceSpanUs
            val stepTimelineUs = (endUs - step.startUs) / step.speed.toDouble()
            if (remainingUs <= stepTimelineUs) return (step.startUs + remainingUs * step.speed).roundToLong()
            remainingUs -= stepTimelineUs
        }
        return sourceSpanUs
    }
}
