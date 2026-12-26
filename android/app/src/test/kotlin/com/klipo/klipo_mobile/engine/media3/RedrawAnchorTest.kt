package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Test

class RedrawAnchorTest {
    // Two clips of 2 s and 3 s.
    private val starts = longArrayOf(0, 2_000_000, 5_000_000)

    @Test
    fun redrawTargetMs_staysAroundTheAnchorInsideItsClip() {
        // (anchor ms, after) -> expected target ms
        val cases = listOf(
            Triple(1_000L, true, 1_001L), // mid-clip, after
            Triple(1_000L, false, 999L), // mid-clip, before
            Triple(2_000L, false, 2_001L), // on a cut: just after it, in the next clip (never the previous one)
            Triple(2_000L, true, 2_002L), // on a cut, other side of the alternation
            Triple(0L, false, 0L), // at 0
            Triple(1_999L, true, 1_999L), // last millisecond of the first clip
            Triple(5_000L, true, 4_999L), // at the very end
        )
        cases.forEach { (anchor, after, expected) ->
            assertEquals("anchor $anchor after $after", expected, redrawTargetMs(anchor, after, starts))
        }
        // Alternating from one anchor never drifts.
        val visited = (0 until 6).map { redrawTargetMs(3_000, it % 2 == 0, starts) }.toSet()
        assertEquals(setOf(3_001L, 2_999L), visited)
        // A cut inside a millisecond (2000.4 ms): that millisecond starts in the first clip, so the
        // targets are the second clip's first milliseconds after the cut.
        val fractional = longArrayOf(0, 2_000_400, 5_000_000)
        val atCut = (0 until 4).map { redrawTargetMs(2_000, it % 2 == 0, fractional) }.toSet()
        assertEquals(setOf(2_001L, 2_002L), atCut)
    }
}
