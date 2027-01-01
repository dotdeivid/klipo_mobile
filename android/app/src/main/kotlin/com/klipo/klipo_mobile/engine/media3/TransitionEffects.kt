package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Matrix
import androidx.media3.common.util.Size
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.ConvolutionFunction1D
import androidx.media3.effect.GaussianFunction
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.SeparableConvolutionShaderProgram
import com.klipo.klipo_mobile.engine.EngineClip

/** Blur sigma at the cut of a blur transition, as a fraction of the frame height. */
internal const val MAX_BLUR_SIGMA_FRACTION = 0.02f

/** Blur sigmas are rounded to this many pixels, so a ramp does not rebuild the kernel every frame. */
private const val BLUR_STEP_PX = 0.5f

/**
 * How far into its transition a clip of [durationUs] is at [positionUs], from 0 (not in it) to 1
 * (at the cut). A span of [inUs] at the start and one of [outUs] at the end; [easeOut] shapes the
 * start (the effect settles) and [easeIn] the end (it builds up).
 */
internal fun transitionAmount(
    positionUs: Long,
    durationUs: Long,
    inUs: Long,
    outUs: Long,
    easeIn: (Float) -> Float = { it },
    easeOut: (Float) -> Float = { it },
): Float {
    var amount = 0f
    if (inUs > 0 && positionUs < inUs) {
        val t = (positionUs.toFloat() / inUs).coerceIn(0f, 1f)
        amount = maxOf(amount, 1f - easeOut(t))
    }
    val fromEndUs = durationUs - positionUs
    if (outUs > 0 && fromEndUs < outUs) {
        val t = (1f - fromEndUs.toFloat() / outUs).coerceIn(0f, 1f)
        amount = maxOf(amount, easeIn(t))
    }
    return amount
}

/**
 * Zoom: the clip starts [inScale] times its size and settles to 1x over [inUs], and goes from 1x to
 * [outScale] over the last [outUs]. The change is quadratic: it builds up slowly towards the end and
 * settles fast from the start. Works the same below 1x (it shrinks) and above it (it grows).
 */
internal fun zoomScale(
    positionUs: Long,
    durationUs: Long,
    inUs: Long,
    outUs: Long,
    inScale: Float,
    outScale: Float,
): Float {
    val inAmount = transitionAmount(positionUs, durationUs, inUs, 0, easeOut = { 1f - (1f - it) * (1f - it) })
    val outAmount = transitionAmount(positionUs, durationUs, 0, outUs, easeIn = { it * it })
    return 1f + (inScale - 1f) * inAmount + (outScale - 1f) * outAmount
}

/** A zoom's spans (see [FadeSource]) with the scales it reaches at the start and at the end. */
internal class ZoomSource(val span: FadeSource, val inScale: () -> Float, val outScale: () -> Float)

/**
 * Blur transition: Gaussian sigma in pixels for a frame of [heightPx], linear towards and from the cut. A [steady]
 * blur (the "Desenfoque" filter) keeps the strongest one over the whole clip.
 */
internal fun blurSigma(positionUs: Long, durationUs: Long, inUs: Long, outUs: Long, heightPx: Int, steady: Boolean = false): Float {
    val amount = if (steady) 1f else transitionAmount(positionUs, durationUs, inUs, outUs)
    val sigma = amount * MAX_BLUR_SIGMA_FRACTION * heightPx
    return Math.round(sigma / BLUR_STEP_PX) * BLUR_STEP_PX
}

/**
 * Scales a clip's frames about their centre at its zoom spans: above 1x they are cropped to the canvas,
 * below 1x the canvas background shows around them. Frames arrive with timeline times, so the clip's
 * position is the frame time minus [timelineStartUs].
 */
@OptIn(UnstableApi::class)
internal class ZoomTransition(private val zoom: ZoomSource, private val timelineStartUs: Long) : MatrixTransformation {
    private val matrix = Matrix()

    override fun getMatrix(presentationTimeUs: Long): Matrix {
        val span = zoom.span
        val scale = zoomScale(
            presentationTimeUs - timelineStartUs, span.durationUs, span.inUs(), span.outUs(),
            zoom.inScale(), zoom.outScale(),
        )
        matrix.setScale(scale, scale)
        return matrix
    }
}

/**
 * Blurs a clip's frames at its transitions, or all of them while [steady]; a pass-through kernel when idle.
 * With [bypassIdle] the idle frames skip the convolution altogether (preview, where the effect is always attached).
 */
@OptIn(UnstableApi::class)
internal class BlurTransition(
    private val span: FadeSource,
    private val timelineStartUs: Long,
    private val bypassIdle: Boolean = false,
    private val steady: () -> Boolean = { false },
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        val blur = convolution(context, useHdr)
        if (!bypassIdle) return blur
        return IdleBlurShaderProgram(blur) { presentationTimeUs, heightPx ->
            sigmaAt(presentationTimeUs, heightPx) <= 0f
        }
    }

    private fun convolution(context: Context, useHdr: Boolean) =
        SeparableConvolutionShaderProgram(
            context,
            useHdr,
            object : ConvolutionFunction1D.Provider {
                private var heightPx = 0

                override fun configure(inputSize: Size): Size {
                    heightPx = inputSize.height
                    return inputSize
                }

                override fun getConvolution(presentationTimeUs: Long): ConvolutionFunction1D {
                    val sigma = sigmaAt(presentationTimeUs, heightPx)
                    return if (sigma > 0f) GaussianFunction(sigma, 3f) else PassThrough
                }
            },
        )

    private fun sigmaAt(presentationTimeUs: Long, heightPx: Int) = blurSigma(
        presentationTimeUs - timelineStartUs, span.durationUs, span.inUs(), span.outUs(), heightPx, steady(),
    )

    /** Samples only the pixel itself. */
    private object PassThrough : ConvolutionFunction1D {
        override fun domainStart() = -0.5f
        override fun domainEnd() = 0.5f
        override fun value(samplePosition: Float) = 1f
    }
}

/** The zoom effect of [this] clip (its own and its transitions'), placed at [timelineStartUs]; null without any. */
@OptIn(UnstableApi::class)
internal fun EngineClip.zoomEffect(timelineStartUs: Long): Effect? =
    if (zoomInUs > 0 || zoomOutUs > 0) {
        ZoomTransition(
            ZoomSource(FadeSource(durationUs, { zoomInUs }, { zoomOutUs }), { zoomInScale }, { zoomOutScale }),
            timelineStartUs,
        )
    } else null

/** The blur effect of [this] clip (its filter's and its transitions'), placed at [timelineStartUs]; null without any. */
@OptIn(UnstableApi::class)
internal fun EngineClip.blurEffect(timelineStartUs: Long): Effect? =
    if (steadyBlur || blurInUs > 0 || blurOutUs > 0) {
        BlurTransition(FadeSource(durationUs, { blurInUs }, { blurOutUs }), timelineStartUs, steady = { steadyBlur })
    } else null
