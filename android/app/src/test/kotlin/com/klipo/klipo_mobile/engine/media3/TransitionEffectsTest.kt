package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TransitionEffectsTest {
    private class Case(val name: String, val position: Long, val inUs: Long, val outUs: Long, val scale: Float, val sigma: Float)

    private val duration = 4_000_000L
    private val span = 500_000L

    @Test
    fun zoomScaleAndBlurSigma_followTheSpansAtBothEnds() {
        val height = 1000
        val maxSigma = MAX_BLUR_SIGMA_FRACTION * height
        listOf(
            Case("idle middle", 2_000_000L, span, span, 1f, 0f),
            Case("no spans", 0L, 0L, 0L, 1f, 0f),
            Case("start of the clip is at full effect", 0L, span, span, MAX_TRANSITION_ZOOM, maxSigma),
            Case("end of the in span is idle", span, span, span, 1f, 0f),
            Case("cut at the clip's end is at full effect", duration, span, span, MAX_TRANSITION_ZOOM, maxSigma),
            Case("start of the out span is idle", duration - span, span, span, 1f, 0f),
            Case("only an in span leaves the end alone", duration, span, 0L, 1f, 0f),
        ).forEach { c ->
            assertEquals(c.name, c.scale, zoomScale(c.position, duration, c.inUs, c.outUs), 1e-4f)
            assertEquals(c.name, c.sigma, blurSigma(c.position, duration, c.inUs, c.outUs, height), 0.5f)
        }

        // Eased: the zoom out of the clip starts slow, the one into the next settles fast.
        val halfOut = zoomScale(duration - span / 2, duration, 0, span)
        assertTrue("ease-in below the linear midpoint", halfOut < 1f + (MAX_TRANSITION_ZOOM - 1f) / 2)
        val halfIn = zoomScale(span / 2, duration, span, 0)
        assertTrue("ease-out below the linear midpoint", halfIn < 1f + (MAX_TRANSITION_ZOOM - 1f) / 2)
        // Monotonic towards the cut, blur is quantized.
        assertTrue(blurSigma(duration - span / 4, duration, 0, span, height) > blurSigma(duration - span / 2, duration, 0, span, height))
        assertEquals(0f, blurSigma(duration - span, duration, 0, span, height) % 0.5f, 0f)
    }
}
