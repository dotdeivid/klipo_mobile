package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ColorAdjustEffectsTest {
    private class Case(val name: String, val adjust: ColorAdjust, val input: FloatArray, val expected: FloatArray)

    /** Applies the column-major matrix to the pixel [rgb], as the shader does. */
    private fun apply(matrix: FloatArray, rgb: FloatArray) = FloatArray(3) { row ->
        matrix[row] * rgb[0] + matrix[4 + row] * rgb[1] + matrix[8 + row] * rgb[2] + matrix[12 + row]
    }

    @Test
    fun colorAdjustMatrix_mapsPixelsLikeTheSliders() {
        val identity = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
        assertArrayEquals("neutral is the identity", identity, colorAdjustMatrix(ColorAdjust.NEUTRAL), 1e-6f)
        assertTrue(ColorAdjust.NEUTRAL.isNeutral && !ColorAdjust.NEUTRAL.hasMatrix)
        assertTrue("a vignette alone needs no matrix", !ColorAdjust(vignette = 50).hasMatrix)

        val gray = floatArrayOf(0.5f, 0.5f, 0.5f)
        val color = floatArrayOf(0.8f, 0.4f, 0.2f)
        val luma = 0.2126f * 0.8f + 0.7152f * 0.4f + 0.0722f * 0.2f
        listOf(
            Case("brightness +100 adds the full shift", ColorAdjust(brightness = 100), gray, floatArrayOf(0.8f, 0.8f, 0.8f)),
            Case("brightness -100 subtracts it", ColorAdjust(brightness = -100), gray, floatArrayOf(0.2f, 0.2f, 0.2f)),
            Case("contrast keeps mid gray", ColorAdjust(contrast = 100), gray, gray),
            Case(
                "contrast +100 stretches around mid gray by 1.5",
                ColorAdjust(contrast = 100),
                floatArrayOf(0.8f, 0.2f, 0.5f),
                floatArrayOf(0.95f, 0.05f, 0.5f),
            ),
            Case("saturation -100 is the luma gray", ColorAdjust(saturation = -100), color, floatArrayOf(luma, luma, luma)),
            Case("saturation 0 keeps colors", ColorAdjust(saturation = 0, brightness = 0), color, color),
            Case(
                "temperature +100 warms: more red, less blue",
                ColorAdjust(temperature = 100),
                gray,
                floatArrayOf(0.575f, 0.5f, 0.425f),
            ),
            Case(
                "temperature -100 cools",
                ColorAdjust(temperature = -100),
                gray,
                floatArrayOf(0.425f, 0.5f, 0.575f),
            ),
            Case(
                "adjustments combine: saturation, then contrast, then brightness",
                ColorAdjust(brightness = 50, contrast = 100, saturation = -100),
                color,
                floatArrayOf(1.5f * luma - 0.25f + 0.15f, 1.5f * luma - 0.25f + 0.15f, 1.5f * luma - 0.25f + 0.15f),
            ),
        ).forEach { c ->
            assertArrayEquals(c.name, c.expected, apply(colorAdjustMatrix(c.adjust), c.input), 1e-4f)
        }

        // The output buffer is reused between frames and overwritten whole.
        val shared = FloatArray(16) { 9f }
        colorAdjustMatrix(ColorAdjust(brightness = 100), shared)
        assertEquals(1f, shared[15], 0f)
        assertArrayEquals(colorAdjustMatrix(ColorAdjust(brightness = 100)), shared, 0f)
    }
}
