package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Test

class OverlayLanesTest {
    @Test
    fun assignOverlayLanes_separatesOverlapsAndKeepsStackingOrder() {
        val spans = listOf(
            TimeSpan(0, 10), // lane 0
            TimeSpan(5, 15), // overlaps the first: lane 1
            TimeSpan(10, 20), // overlaps only the second (lane 1): lane 2, so it stays on top of it
            TimeSpan(20, 30), // overlaps nothing: lane 0
            TimeSpan(12, 14), // overlaps the second and third: above both, lane 3
        )
        assertEquals(listOf(0, 1, 2, 0, 3), assignOverlayLanes(spans))
        assertEquals(emptyList<Int>(), assignOverlayLanes(emptyList()))
    }
}
