package com.klipo.klipo_mobile.engine

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToLong

/**
 * How a clip's speed varies along it. The body plays at [bodySpeed]: the ramp
 * in's speed when there is one, else the clip's general [speed]. A ramp in
 * goes linearly from 1x to [rampInSpeed] over [rampInUs] of timeline at the
 * start; a ramp out goes from the body speed to [rampOutSpeed] over the last
 * [rampOutUs]. Mirrors the Dart `SpeedCurve`; a ramp of length D between
 * speeds a and b consumes D * (a + b) / 2 of source.
 */
class SpeedCurve(
    private val sourceSpanUs: Long,
    private val speed: Float,
    rampInUs: Long = 0,
    private val rampInSpeed: Float = 1f,
    rampOutUs: Long = 0,
    private val rampOutSpeed: Float = 1f,
) {
    private val rampInUs = max(0L, rampInUs)
    private val rampOutUs = max(0L, rampOutUs)

    val hasRamps get() = rampInUs > 0 || rampOutUs > 0

    /** Speed of the middle of the clip. */
    val bodySpeed get() = if (rampInUs > 0) rampInSpeed else speed

    /** Fastest speed anywhere along the clip. */
    val maxSpeed
        get() = max(bodySpeed, max(if (rampInUs > 0) rampInSpeed else 0f, if (rampOutUs > 0) rampOutSpeed else 0f))

    private val body get() = bodySpeed.toDouble()
    private val inSourceUs get() = rampInUs * (1 + rampInSpeed.toDouble()) / 2
    private val outSourceUs get() = rampOutUs * (body + rampOutSpeed.toDouble()) / 2

    private val exactDurationUs: Double
        get() = rampInUs + rampOutUs + (sourceSpanUs - inSourceUs - outSourceUs) / body

    /** Length on the timeline. */
    val durationUs: Long
        get() = when {
            hasRamps -> exactDurationUs.roundToLong()
            speed == 1f -> sourceSpanUs
            else -> (sourceSpanUs / speed.toDouble()).roundToLong()
        }

    /** Source time, from the clip's start, covered by [timelineUs]. */
    fun sourceAt(timelineUs: Long): Long {
        if (!hasRamps) return if (speed == 1f) timelineUs else (timelineUs * speed.toDouble()).roundToLong()
        val total = exactDurationUs
        val t = timelineUs.toDouble().coerceIn(0.0, total)
        val outStart = total - rampOutUs
        val source = when {
            t < rampInUs -> t + (rampInSpeed - 1) * t * t / (2 * rampInUs)
            t <= outStart -> inSourceUs + body * (t - rampInUs)
            else -> {
                val tau = t - outStart
                sourceSpanUs - outSourceUs + body * tau + (rampOutSpeed - body) * tau * tau / (2 * rampOutUs)
            }
        }
        return source.roundToLong()
    }

    /**
     * The curve as the engine plays it: a piece of constant speed per step.
     * Ramps are cut in steps of at most [STEP_US] of timeline, each at its
     * midpoint speed, which consumes exactly the source the ramp does.
     */
    private fun steps(): List<Pair<Float, Double>> {
        if (!hasRamps) return listOf(speed to sourceSpanUs.toDouble())
        val result = ArrayList<Pair<Float, Double>>()
        fun ramp(lengthUs: Long, from: Double, to: Double) {
            if (lengthUs <= 0) return
            val count = ceil(lengthUs.toDouble() / STEP_US).toInt()
            val stepLengthUs = lengthUs.toDouble() / count
            for (i in 0 until count) {
                val mid = from + (to - from) * (i + 0.5) / count
                result += mid.toFloat() to stepLengthUs * mid
            }
        }
        ramp(rampInUs, 1.0, rampInSpeed.toDouble())
        val middleSourceUs = sourceSpanUs - inSourceUs - outSourceUs
        if (middleSourceUs > 0) result += bodySpeed to middleSourceUs
        ramp(rampOutUs, body, rampOutSpeed.toDouble())
        return result
    }

    /**
     * Where each constant-speed step starts, in source time from the start of
     * the clip (the time base Media3's SpeedProvider reads), and its speed.
     */
    fun stepStarts(): Pair<LongArray, FloatArray> {
        val starts = ArrayList<Long>()
        val speeds = ArrayList<Float>()
        var cursorUs = 0.0
        for ((stepSpeed, sourceUs) in steps()) {
            val start = cursorUs.roundToLong()
            // Steps shorter than a microsecond fold into the previous one.
            if (starts.isEmpty() || start > starts.last()) {
                starts += start
                speeds += stepSpeed
            }
            cursorUs += sourceUs
        }
        return starts.toLongArray() to speeds.toFloatArray()
    }

    companion object {
        /** Longest step of a stepped ramp. */
        const val STEP_US = 100_000L
    }
}
