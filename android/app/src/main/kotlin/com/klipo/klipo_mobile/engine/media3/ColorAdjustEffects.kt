package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust

/** Brightness at +/-100 shifts each channel by this much. */
internal const val MAX_BRIGHTNESS_SHIFT = 0.3f

/** Contrast at +/-100 scales around mid gray by 1 +/- this much. */
internal const val MAX_CONTRAST_SCALE = 0.5f

/** Temperature at +/-100 scales red by 1 +/- this much and blue by 1 -/+ this much. */
internal const val MAX_TEMPERATURE_SHIFT = 0.15f

/** How dark the corners get with the vignette at 100. */
internal const val MAX_VIGNETTE_DARKENING = 0.7f

private const val LUMA_R = 0.2126f
private const val LUMA_G = 0.7152f
private const val LUMA_B = 0.0722f

/**
 * The 4x4 column-major RGB matrix (as [RgbMatrix] takes it) of [adjust]'s brightness, contrast,
 * saturation and temperature, written into [out]. Applied in that order's reverse to a pixel:
 * saturation first, then contrast, brightness and temperature. All neutral gives the identity.
 */
internal fun colorAdjustMatrix(adjust: ColorAdjust, out: FloatArray = FloatArray(16)): FloatArray {
    val saturation = 1f + adjust.saturation / 100f
    val contrast = 1f + adjust.contrast / 100f * MAX_CONTRAST_SCALE
    val shift = adjust.brightness / 100f * MAX_BRIGHTNESS_SHIFT
    val warmth = adjust.temperature / 100f * MAX_TEMPERATURE_SHIFT
    val gains = floatArrayOf(1f + warmth, 1f, 1f - warmth)
    val luma = floatArrayOf(LUMA_R, LUMA_G, LUMA_B)
    // Contrast pivots around mid gray: out = contrast * x + 0.5 * (1 - contrast), then brightness.
    val offset = 0.5f * (1f - contrast) + shift
    out.fill(0f)
    for (row in 0 until 3) {
        for (col in 0 until 3) {
            val mixed = (1f - saturation) * luma[col] + if (row == col) saturation else 0f
            out[col * 4 + row] = gains[row] * contrast * mixed
        }
        out[12 + row] = gains[row] * offset
    }
    out[15] = 1f
    return out
}
