package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Test

class ClipTimelineTest {
    // Two clips of 2 s and 3 s: starts 0, 2 s, 5 s (total).
    private val timeline = ClipTimeline(longArrayOf(0, 2_000_000, 5_000_000))

    @Test
    fun globalMs_mapsClipOffsetsAndClampsToTheClip() {
        // (clip, offset us) -> expected timeline ms
        val cases = listOf(
            Triple(0, 500_000L, 500L),
            Triple(1, 1_000_000L, 3_000L),
            Triple(0, 9_000_000L, 2_000L), // past the clip end
            Triple(1, -5L, 2_000L), // before the clip start
            Triple(7, 0L, 2_000L), // clip index clamped to the last clip
            Triple(-3, 100_000L, 100L), // clip index clamped to the first clip
        )
        cases.forEach { (clip, offset, expected) ->
            assertEquals("clip $clip offset $offset", expected, timeline.globalMs(clip, offset))
        }
    }

    @Test
    fun locate_findsTheClipAndAPositionOnACutBelongsToTheNextOne() {
        // timeline us -> expected (clip, offset us)
        val cases = listOf(
            0L to (0 to 0L),
            1_999_999L to (0 to 1_999_999L),
            2_000_000L to (1 to 0L), // on the cut
            4_000_000L to (1 to 2_000_000L),
            5_000_000L to (1 to 3_000_000L), // the end stays in the last clip
            9_000_000L to (1 to 3_000_000L), // clamped past the end
        )
        cases.forEach { (global, expected) ->
            assertEquals("global $global", expected, timeline.locate(global))
        }
    }
}
