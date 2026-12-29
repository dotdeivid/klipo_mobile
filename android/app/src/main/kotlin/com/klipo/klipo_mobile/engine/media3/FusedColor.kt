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
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import kotlin.math.hypot

/**
 * What the fused color pass needs for one frame: whether a filter applies, the adjust matrix, the
 * vignette darkening at the corners and the fade gain. Written by [colorLookUniforms].
 */
internal class ColorLookUniforms {
    var hasLut = false
    val matrix = FloatArray(16)
    var vignette = 0f
    var gain = 1f
}

/**
 * Fills [out] for the frame at [positionUs] of the clip (its position, not the timeline's). HDR
 * frames, whose colors the filter and adjustments do not support, get neutral values but still the
 * fade gain. A null [fade] never darkens.
 */
internal fun colorLookUniforms(
    lutAsset: String?,
    adjust: ColorAdjust,
    fade: FadeSource?,
    positionUs: Long,
    useHdr: Boolean,
    out: ColorLookUniforms,
) {
    out.gain = fade?.let { fadeGain(positionUs, it.durationUs, it.inUs(), it.outUs()) } ?: 1f
    if (useHdr) {
        out.hasLut = false
        out.vignette = 0f
        colorAdjustMatrix(ColorAdjust.NEUTRAL, out.matrix)
    } else {
        out.hasLut = lutAsset != null
        out.vignette = adjust.vignette.coerceIn(0, 100) / 100f * MAX_VIGNETTE_DARKENING
        colorAdjustMatrix(adjust, out.matrix)
    }
}

/**
 * The color of a clip's frames in a single draw: the filter (a 3D LUT), then the adjustments, the
 * vignette and the fades. [lut], [adjust] and [fade] are read on every frame, so the preview
 * changes them while playing without rebuilding anything. The fade multiplies every channel by a
 * constant, so it commutes with the fitting, zoom and blur that follow, and sits here instead of
 * in a pass of its own. Frames arrive with timeline times, so the clip's position is the frame
 * time minus [timelineStartUs].
 */
@OptIn(UnstableApi::class)
internal class FusedColor(
    private val lut: () -> String?,
    private val adjust: () -> ColorAdjust,
    private val fade: FadeSource?,
    private val timelineStartUs: Long,
    private val context: Context,
    private val filterLuts: FilterLuts,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        FusedColorProgram(useHdr, lut, adjust, fade, timelineStartUs, this.context, filterLuts)
}

@OptIn(UnstableApi::class)
private class FusedColorProgram(
    private val useHdr: Boolean,
    private val lut: () -> String?,
    private val adjust: () -> ColorAdjust,
    private val fade: FadeSource?,
    private val timelineStartUs: Long,
    context: Context,
    filterLuts: FilterLuts,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program: GlProgram
    private val lutTexture = LutTexture(context, filterLuts)
    private val uniforms = ColorLookUniforms()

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
            val asset = lut()
            colorLookUniforms(asset, adjust(), fade, presentationTimeUs - timelineStartUs, useHdr, uniforms)
            program.use()
            program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            if (uniforms.hasLut) {
                program.setSamplerTexIdUniform("uColorLut", lutTexture.textureFor(asset), 1)
                program.setFloatUniform("uColorLutLength", lutTexture.length.toFloat())
            } else {
                lutTexture.clear()
                program.setSamplerTexIdUniform("uColorLut", inputTexId, 1)
                program.setFloatUniform("uColorLutLength", 0f)
            }
            program.setFloatUniform("uSdr", if (useHdr) 0f else 1f)
            program.setFloatsUniform("uRgbMatrix", uniforms.matrix)
            program.setFloatUniform("uVignette", uniforms.vignette)
            program.setFloatUniform("uGain", uniforms.gain)
            program.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
    }

    override fun release() {
        super.release()
        try {
            lutTexture.clear()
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

        // The LUT lookup is the one of Media3's ColorLutShaderProgram: a N x N^2 2D texture, each
        // z-plane (red) stacked vertically, trilinear by two bilinear samples.
        const val FRAGMENT_SHADER = """
            precision highp float;
            uniform sampler2D uTexSampler;
            uniform sampler2D uColorLut;
            uniform float uColorLutLength;
            uniform float uSdr;
            uniform mat4 uRgbMatrix;
            uniform float uVignette;
            uniform float uGain;
            uniform vec2 uExtent;
            varying vec2 vTexCoord;

            vec3 applyLookup(vec3 color) {
              float redCoord = color.r * (uColorLutLength - 1.0);
              float redCoordLow = clamp(floor(redCoord), 0.0, uColorLutLength - 2.0);
              float lowerY = (0.5 + redCoordLow * uColorLutLength + color.g * (uColorLutLength - 1.0))
                  / (uColorLutLength * uColorLutLength);
              float upperY = lowerY + 1.0 / uColorLutLength;
              float x = (0.5 + color.b * (uColorLutLength - 1.0)) / uColorLutLength;
              vec3 lowerRgb = texture2D(uColorLut, vec2(x, lowerY)).rgb;
              vec3 upperRgb = texture2D(uColorLut, vec2(x, upperY)).rgb;
              return mix(lowerRgb, upperRgb, redCoord - redCoordLow);
            }

            void main() {
              vec4 color = texture2D(uTexSampler, vTexCoord);
              vec3 rgb = color.rgb;
              // HDR frames (uSdr 0) skip the look; only the fade gain applies.
              if (uSdr > 0.5) {
                if (uColorLutLength > 0.0) rgb = applyLookup(rgb);
                rgb = clamp((uRgbMatrix * vec4(rgb, 1.0)).rgb, 0.0, 1.0);
                if (uVignette > 0.0) {
                  float distance = length((vTexCoord - 0.5) * uExtent);
                  rgb *= 1.0 - uVignette * smoothstep(0.35, 1.0, distance);
                }
              }
              gl_FragColor = vec4(rgb * uGain, color.a);
            }
        """
    }
}

/**
 * The fused color effect for [this] clip, fixed at its start (export, scrubbing); null when it has
 * no filter, adjustments or (with [withFade]) fades. [timelineStartUs] places its fades.
 */
@OptIn(UnstableApi::class)
internal fun EngineClip.colorEffect(context: Context, filterLuts: FilterLuts, timelineStartUs: Long, withFade: Boolean): Effect? {
    val fades = withFade && hasFades
    if (!hasLook && !fades) return null
    val lutAsset = lutAsset
    val adjust = adjust
    return FusedColor({ lutAsset }, { adjust }, if (fades) FadeSource.of(this) else null, timelineStartUs, context, filterLuts)
}
