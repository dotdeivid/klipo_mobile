package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import androidx.media3.common.audio.AudioProcessor.UnhandledAudioFormatException
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import com.klipo.klipo_mobile.engine.EngineClip
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.tanh

/**
 * Multiplies the sound by the gain [gain] returns, read for every buffer so
 * the preview can change it while playing. A change ramps over one buffer
 * instead of clicking. Unlike Media3's GainProcessor, samples are clipped to
 * the valid range, so gains above 1 saturate instead of wrapping around into
 * loud noise.
 *
 * With a [fade] the sound also fades from and to silence at the clip's
 * edges; the position in the clip comes from the stream position given on
 * each flush plus the samples processed since.
 *
 * With [live] false the processor is skipped when the gain is 1 and there is
 * no fade.
 */
@OptIn(UnstableApi::class)
internal class VolumeAudioProcessor(
    private val live: Boolean,
    private val fade: EngineClip? = null,
    private val gain: () -> Float,
) : BaseAudioProcessor() {

    private var appliedGain = Float.NaN
    private var positionUs = 0L

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT &&
            inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT
        ) {
            throw UnhandledAudioFormatException(inputAudioFormat)
        }
        return if (!live && gain() == 1f && fade == null) AudioFormat.NOT_SET else inputAudioFormat
    }

    override fun onFlush(streamMetadata: StreamMetadata) {
        // After a seek the new gain applies at once.
        appliedGain = Float.NaN
        // The position in the clip where the next buffers start.
        positionUs = streamMetadata.positionOffsetUs
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val target = gain()
        val from = if (appliedGain.isNaN()) target else appliedGain
        appliedGain = target
        val output = replaceOutputBuffer(inputBuffer.remaining())
        val bytesPerSample = if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) 2 else 4
        val frames = inputBuffer.remaining() / (bytesPerSample * inputAudioFormat.channelCount)
        val sampleRate = inputAudioFormat.sampleRate
        val startUs = positionUs
        var frame = 0
        while (inputBuffer.hasRemaining()) {
            var g = if (from == target || frames <= 1) target else from + (target - from) * frame / (frames - 1)
            if (fade != null) {
                val atUs = startUs + frame * 1_000_000L / sampleRate
                g *= fadeGain(atUs, fade.durationUs, fade.fadeInUs, fade.fadeOutUs)
            }
            repeat(inputAudioFormat.channelCount) {
                if (bytesPerSample == 2) {
                    val sample = softLimit(inputBuffer.short / SHORT_SCALE * g, g) * SHORT_SCALE
                    output.putShort(sample.coerceIn(SHORT_MIN, SHORT_MAX).toInt().toShort())
                } else {
                    output.putFloat(softLimit(inputBuffer.float * g, g).coerceIn(-1f, 1f))
                }
            }
            frame++
        }
        positionUs = startUs + frames * 1_000_000L / sampleRate
        output.flip()
    }

    private companion object {
        const val SHORT_MIN = Short.MIN_VALUE.toFloat()
        const val SHORT_MAX = Short.MAX_VALUE.toFloat()
        const val SHORT_SCALE = 32768f

        /**
         * Keeps a boosted sample ([gain] above 1) under full scale with a soft
         * curve above the knee, instead of clipping it, which distorts. At or
         * below unity gain samples cannot overflow and pass unchanged.
         */
        fun softLimit(sample: Float, gain: Float): Float {
            if (gain <= 1f) return sample
            return bend(sample)
        }
    }
}

/** Level above which [bend] curves a sample instead of cutting it off. */
private const val LIMITER_KNEE = 0.8f

/** Soft curve above the knee that keeps a sample under full scale; unchanged below it. */
internal fun bend(sample: Float): Float {
    val level = abs(sample)
    if (level <= LIMITER_KNEE) return sample
    val room = 1f - LIMITER_KNEE
    val bent = LIMITER_KNEE + room * tanh((level - LIMITER_KNEE) / room)
    return if (sample < 0) -bent else bent
}

/**
 * Master soft limiter for the summed tracks: the mix of a loud video and a
 * loud music track can reach 2.0 and clip. Transparent below the knee.
 */
@OptIn(UnstableApi::class)
internal class MasterLimiter : BaseAudioProcessor() {
    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT &&
            inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT
        ) {
            throw UnhandledAudioFormatException(inputAudioFormat)
        }
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val output = replaceOutputBuffer(inputBuffer.remaining())
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) {
            while (inputBuffer.hasRemaining()) {
                val sample = bend(inputBuffer.short / 32768f) * 32768f
                output.putShort(sample.coerceIn(Short.MIN_VALUE.toFloat(), Short.MAX_VALUE.toFloat()).toInt().toShort())
            }
        } else {
            while (inputBuffer.hasRemaining()) {
                output.putFloat(bend(inputBuffer.float).coerceIn(-1f, 1f))
            }
        }
        output.flip()
    }
}

/** Sound processing for the exported clip: none at its original volume without fades. */
@OptIn(UnstableApi::class)
internal fun EngineClip.audioEffects() =
    if (volume == 1f && !hasFades) {
        emptyList()
    } else {
        listOf(VolumeAudioProcessor(live = false, fade = takeIf { it.hasFades }) { volume })
    }
