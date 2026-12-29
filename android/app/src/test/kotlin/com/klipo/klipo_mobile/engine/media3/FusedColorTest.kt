package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class FusedColorTest {
    private val identity = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
    private val fade = FadeSource(durationUs = 10_000_000, inUs = { 2_000_000 }, outUs = { 0 })

    private class Case(
        val name: String,
        val lut: String?,
        val adjust: ColorAdjust,
        val fade: FadeSource?,
        val positionUs: Long,
        val hdr: Boolean,
        val hasLut: Boolean,
        val matrix: FloatArray,
        val vignette: Float,
        val gain: Float,
    )

    @Test
    fun colorLookUniforms_followFilterAdjustVignetteAndFade() {
        val bright = ColorAdjust(brightness = 100, vignette = 50)
        listOf(
            Case("neutral", null, ColorAdjust.NEUTRAL, null, 0, false, false, identity, 0f, 1f),
            Case("filter only", "lut.png", ColorAdjust.NEUTRAL, null, 0, false, true, identity, 0f, 1f),
            Case("adjust and vignette", null, bright, null, 0, false, false, colorAdjustMatrix(bright), 0.5f * MAX_VIGNETTE_DARKENING, 1f),
            Case("fade-in half way", null, ColorAdjust.NEUTRAL, fade, 1_000_000, false, false, identity, 0f, 0.5f),
            Case("past the fade", null, ColorAdjust.NEUTRAL, fade, 5_000_000, false, false, identity, 0f, 1f),
            Case("hdr skips the look but fades", "lut.png", bright, fade, 1_000_000, true, false, identity, 0f, 0.5f),
        ).forEach { c ->
            val out = ColorLookUniforms()
            colorLookUniforms(c.lut, c.adjust, c.fade, c.positionUs, c.hdr, out)
            assertEquals(c.name, c.hasLut, out.hasLut)
            assertArrayEquals(c.name, c.matrix, out.matrix, 1e-6f)
            assertEquals(c.name, c.vignette, out.vignette, 1e-6f)
            assertEquals(c.name, c.gain, out.gain, 1e-6f)
        }
    }
}
