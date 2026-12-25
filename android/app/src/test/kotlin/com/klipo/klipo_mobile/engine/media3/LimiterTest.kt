package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LimiterTest {
    @Test
    fun bend_isTransparentBelowKneeAndNeverReachesFullScale() {
        val unchanged = listOf(0f, 0.3f, -0.5f, 0.8f, -0.8f)
        unchanged.forEach { assertEquals("below knee $it", it, bend(it), 0f) }

        listOf(0.9f, 1f, 2f, 10f, -0.9f, -2f).forEach {
            val out = bend(it)
            assertTrue("$it -> $out never exceeds full scale", kotlin.math.abs(out) <= 1f)
            assertTrue("$it -> $out keeps the sign and exceeds the knee", kotlin.math.abs(out) > 0.8f && out * it > 0)
        }
        // Monotonic: a louder input never comes out quieter.
        assertTrue(bend(1.5f) > bend(1f))
    }

    @Test
    fun softLimit_onlyBendsWhenBoosted() {
        // gain, sample, expected
        listOf(
            Triple(1f, 1.5f, 1.5f), // at unity the sample passes unchanged
            Triple(0.5f, 0.9f, 0.9f), // attenuated: unchanged
            Triple(2f, 0.5f, 0.5f), // boosted but below the knee: transparent
            Triple(2f, 1.5f, bend(1.5f)), // boosted above the knee: bent
        ).forEach { (gain, sample, expected) ->
            assertEquals("gain $gain sample $sample", expected, softLimit(sample, gain), 0f)
        }
    }
}
