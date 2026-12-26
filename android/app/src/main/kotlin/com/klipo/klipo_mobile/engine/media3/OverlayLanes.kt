package com.klipo.klipo_mobile.engine.media3

/** A half-open time span, in microseconds. */
internal data class TimeSpan(val startUs: Long, val endUs: Long)

/**
 * The lane of every span of [spans], in the same order. [spans] are in drawing order (later ones on top) and lanes
 * are drawn from 0 up, so each span goes to the lane just above the highest lane of the earlier spans it overlaps
 * (0 when it overlaps none): overlapping spans never share a lane and keep their stacking order.
 */
internal fun assignOverlayLanes(spans: List<TimeSpan>): List<Int> {
    val lanes = IntArray(spans.size)
    for (i in spans.indices) {
        var lane = 0
        for (j in 0 until i) {
            if (spans[j].overlaps(spans[i])) lane = maxOf(lane, lanes[j] + 1)
        }
        lanes[i] = lane
    }
    return lanes.toList()
}

private fun TimeSpan.overlaps(other: TimeSpan) = startUs < other.endUs && other.startUs < endUs
