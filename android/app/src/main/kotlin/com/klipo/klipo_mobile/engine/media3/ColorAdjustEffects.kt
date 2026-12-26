package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.opengl.GLES20
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.RgbMatrix
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import kotlin.math.hypot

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

/**
 * Brightness, contrast, saturation and temperature as one color matrix. [adjust] is read on every
 * frame, so the preview changes it while playing; HDR frames, whose colors differ, pass through.
 */
@OptIn(UnstableApi::class)
internal class RgbAdjust(private val adjust: () -> ColorAdjust) : RgbMatrix {
    private val matrix = FloatArray(16)
    private val identity = GlUtil.create4x4IdentityMatrix()

    override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray =
        if (useHdr) identity else colorAdjustMatrix(adjust(), matrix)
}

/**
 * Darkens the corners of the frame with a smooth falloff that follows the frame's shape (an ellipse
 * through the corners). [strength] (0..100) is read on every frame; at 0 the frame is copied as is.
 * HDR frames pass through.
 */
@OptIn(UnstableApi::class)
internal class Vignette(private val strength: () -> Int) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        if (useHdr) {
            RgbMatrix { _, _ -> GlUtil.create4x4IdentityMatrix() }.toGlShaderProgram(context, true)
        } else {
            VignetteShaderProgram(strength)
        }
}

@OptIn(UnstableApi::class)
private class VignetteShaderProgram(private val strength: () -> Int) : BaseGlShaderProgram(false, 1) {
    private val program: GlProgram

    init {
        try {
            program = GlProgram(VERTEX_SHADER, FRAGMENT_SHADER)
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
        program.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
        )
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        // Scales the centered coordinates so the corners sit at distance 1 whatever the shape.
        val aspect = inputWidth.toFloat() / inputHeight.coerceAtLeast(1)
        val scale = 2f / hypot(aspect, 1f)
        program.setFloatsUniform("uExtent", floatArrayOf(aspect * scale, scale))
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            program.use()
            program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            program.setFloatUniform("uStrength", strength().coerceIn(0, 100) / 100f * MAX_VIGNETTE_DARKENING)
            program.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
    }

    override fun release() {
        super.release()
        try {
            program.delete()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }

    private companion object {
        const val VERTEX_SHADER = """
            attribute vec4 aFramePosition;
            varying vec2 vTexCoord;
            void main() {
              gl_Position = aFramePosition;
              vTexCoord = aFramePosition.xy * 0.5 + 0.5;
            }
        """

        // uStrength is already scaled to the darkening at the corners.
        const val FRAGMENT_SHADER = """
            precision mediump float;
            uniform sampler2D uTexSampler;
            uniform float uStrength;
            uniform vec2 uExtent;
            varying vec2 vTexCoord;
            void main() {
              vec4 color = texture2D(uTexSampler, vTexCoord);
              // Idle (strength 0): a plain copy, no falloff maths.
              if (uStrength <= 0.0) {
                gl_FragColor = color;
                return;
              }
              float distance = length((vTexCoord - 0.5) * uExtent);
              float falloff = smoothstep(0.35, 1.0, distance);
              gl_FragColor = vec4(color.rgb * (1.0 - uStrength * falloff), color.a);
            }
        """
    }
}

/**
 * The effects for the adjustments [this] clip has, fixed at its start (export, scrubbing); empty
 * when it has none. They go after the filter and before the clip is fitted on the canvas.
 */
@OptIn(UnstableApi::class)
internal fun EngineClip.adjustEffects(): List<Effect> {
    val adjust = adjust
    return listOfNotNull(
        if (adjust.hasMatrix) RgbAdjust { adjust } else null,
        if (adjust.vignette > 0) Vignette { adjust.vignette } else null,
    )
}
