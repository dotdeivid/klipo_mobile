package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class StereoMixTest {
    private val h = 0.7071f

    @Test
    fun stereoCoefficients_followsTheItuDownmix() {
        // channel count -> expected (L, R) pairs per input channel
        val cases = mapOf(
            3 to floatArrayOf(1f, 0f, 0f, 1f, h, h), // L R C
            4 to floatArrayOf(1f, 0f, 0f, 1f, h, 0f, 0f, h), // L R Ls Rs
            6 to floatArrayOf(1f, 0f, 0f, 1f, h, h, 0f, 0f, h, 0f, 0f, h), // 5.1: LFE dropped
            8 to floatArrayOf(1f, 0f, 0f, 1f, h, h, 0f, 0f, h, 0f, 0f, h, h, 0f, 0f, h), // 7.1
        )
        cases.forEach { (channels, expected) ->
            assertArrayEquals("$channels channels", expected, stereoCoefficients(channels), 1e-6f)
        }
    }

    @Test
    fun stereoCoefficients_heightChannelsGoInPairsAndAnOddLastOneToBothSides() {
        val even = stereoCoefficients(10) // 7.1 + one pair
        assertArrayEquals(floatArrayOf(h, 0f, 0f, h), even.copyOfRange(16, 20), 1e-6f)
        val odd = stereoCoefficients(9) // 7.1 + one unpaired
        assertArrayEquals(floatArrayOf(h, h), odd.copyOfRange(16, 18), 1e-6f)
        assertEquals(24 * 2, stereoCoefficients(24).size)
    }
}
