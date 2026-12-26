package com.klipo.klipo_mobile.engine.media3

/**
 * Maps between the player's single timeline and (clip index, offset in clip).
 * [starts] holds the timeline start of each clip, plus the total duration at
 * the end (microseconds). Readable from any thread.
 */
internal class ClipTimeline(starts: LongArray = longArrayOf(0)) {
    @Volatile
    var starts: LongArray = starts

    /** Timeline position in milliseconds of [positionInClipUs] inside [clipIndex]. */
    fun globalMs(clipIndex: Int, positionInClipUs: Long): Long {
        val starts = starts
        val index = clipIndex.coerceIn(0, starts.size - 2)
        val clipDurationUs = starts[index + 1] - starts[index]
        return (starts[index] + positionInClipUs.coerceIn(0, clipDurationUs)) / 1000
    }

    /** Clip under [globalUs]; a position on a cut belongs to the next clip. */
    fun locate(globalUs: Long): Pair<Int, Long> {
        val starts = starts
        val last = starts.size - 2
        for (i in 0 until last) {
            if (globalUs < starts[i + 1]) return i to (globalUs - starts[i]).coerceAtLeast(0)
        }
        return last to (globalUs - starts[last]).coerceIn(0, starts[last + 1] - starts[last])
    }
}

/**
 * The millisecond to seek to so a paused frame is drawn again: 1 ms away from [anchorMs] on the side
 * [after] picks, or [anchorMs] itself when that side falls outside the clip [anchorMs] is in, so two
 * consecutive redraws always seek to two different milliseconds of that clip. A cut
 * belongs to the next clip, also when it falls inside [anchorMs]'s millisecond (cuts are in
 * microseconds): then the targets are that clip's first milliseconds after the cut. Always inside that clip, so
 * a redraw never shows another clip's frame.
 */
internal fun redrawTargetMs(anchorMs: Long, after: Boolean, starts: LongArray): Long {
    if (starts.size < 2) return anchorMs
    val (clip, _) = ClipTimeline(starts).locate(anchorMs * 1000 + 999)
    // Not the cut's own millisecond: a seek exactly onto a cut is not redrawn by the player.
    val first = if (clip == 0) 0L else starts[clip] / 1000 + 1
    val last = maxOf(first, (starts[clip + 1] - 1) / 1000)
    val inside = anchorMs.coerceIn(first, last)
    // The anchor's millisecond starts before the clip: alternate between its first two milliseconds.
    if (inside != anchorMs) return if (after && inside + 1 <= last) inside + 1 else inside
    val target = if (after) anchorMs + 1 else anchorMs - 1
    return if (target in first..last) target else anchorMs
}
