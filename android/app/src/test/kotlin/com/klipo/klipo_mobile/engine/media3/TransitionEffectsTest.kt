package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TransitionEffectsTest {
    private class Case(val name: String, val position: Long, val inUs: Long, val outUs: Long, val scale: Float, val sigma: Float)

    private val grow = 1.4f
    private val shrink = 0.6f

    private val duration = 4_000_000L
    private val span = 500_000L

    @Test
    fun zoomScaleAndBlurSigma_followTheSpansAtBothEnds() {
        val height = 1000
        val maxSigma = MAX_BLUR_SIGMA_FRACTION * height
        listOf(
            Case("idle middle", 2_000_000L, span, span, 1f, 0f),
            Case("no spans", 0L, 0L, 0L, 1f, 0f),
            Case("start of the clip is at full effect", 0L, span, span, grow, maxSigma),
            Case("end of the in span is idle", span, span, span, 1f, 0f),
            Case("cut at the clip's end is at full effect", duration, span, span, grow, maxSigma),
            Case("start of the out span is idle", duration - span, span, span, 1f, 0f),
            Case("only an in span leaves the end alone", duration, span, 0L, 1f, 0f),
        ).forEach { c ->
            assertEquals(c.name, c.scale, zoomScale(c.position, duration, c.inUs, c.outUs, grow, grow), 1e-4f)
            assertEquals(c.name, c.sigma, blurSigma(c.position, duration, c.inUs, c.outUs, height), 0.5f)
        }

        // Eased: the zoom out of the clip starts slow, the one into the next settles fast.
        val halfOut = zoomScale(duration - span / 2, duration, 0, span, grow, grow)
        assertTrue("ease-in below the linear midpoint", halfOut < 1f + (grow - 1f) / 2)
        val halfIn = zoomScale(span / 2, duration, span, 0, grow, grow)
        assertTrue("ease-out below the linear midpoint", halfIn < 1f + (grow - 1f) / 2)
        // Monotonic towards the cut, blur is quantized.
        assertTrue(blurSigma(duration - span / 4, duration, 0, span, height) > blurSigma(duration - span / 2, duration, 0, span, height))
        assertEquals(0f, blurSigma(duration - span, duration, 0, span, height) % 0.5f, 0f)
        // The "Desenfoque" filter keeps the full blur all along, spans or not.
        listOf(0L, 2_000_000L, duration).forEach { position ->
            assertEquals("steady at $position", maxSigma, blurSigma(position, duration, 0L, 0L, height, steady = true), 0.5f)
        }
    }

    @Test
    fun zoomScale_reachesEachEdgesOwnScaleAboveAndBelowOne() {
        listOf(
            // name, position, inScale, outScale, expected
            Triple("zoom in at the start grows from below 1x", 0L, shrink to grow) to shrink,
            Triple("zoom in settled at the end of its span", span, shrink to grow) to 1f,
            Triple("zoom out at the start settles from above 1x", 0L, grow to shrink) to grow,
            Triple("end zoom out shrinks to its scale", duration, grow to shrink) to shrink,
            Triple("end zoom in reaches its scale", duration, shrink to grow) to grow,
            Triple("the middle is untouched", duration / 2, shrink to shrink) to 1f,
        ).forEach { (case, expected) ->
            val (name, position, scales) = case
            assertEquals(name, expected, zoomScale(position, duration, span, span, scales.first, scales.second), 1e-4f)
        }
        // Below 1x the frame shrinks monotonically towards the cut.
        val early = zoomScale(duration - span / 2, duration, 0, span, 1f, shrink)
        val late = zoomScale(duration - span / 4, duration, 0, span, 1f, shrink)
        assertTrue(early in shrink..1f && late < early)
    }
}
