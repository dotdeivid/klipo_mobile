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
