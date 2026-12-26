package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.RgbMatrix
import com.klipo.klipo_mobile.engine.EngineClip

/**
 * Gain at [positionUs] of a clip of [durationUs] that fades in over [fadeInUs]
 * and out over [fadeOutUs]: 0 at the clip's edges, 1 in between.
 */
internal fun fadeGain(positionUs: Long, durationUs: Long, fadeInUs: Long, fadeOutUs: Long): Float {
    var gain = 1f
    if (fadeInUs > 0 && positionUs < fadeInUs) gain = minOf(gain, positionUs.toFloat() / fadeInUs)
    val fromEndUs = durationUs - positionUs
    if (fadeOutUs > 0 && fromEndUs < fadeOutUs) gain = minOf(gain, fromEndUs.toFloat() / fadeOutUs)
    return gain.coerceIn(0f, 1f)
}

/**
 * The fades of one clip of [durationUs]. [inUs] and [outUs] are read on every
 * frame or buffer, so the preview can change them while playing; the export
 * takes them from the clip once ([of]).
 */
internal class FadeSource(val durationUs: Long, val inUs: () -> Long, val outUs: () -> Long) {
    companion object {
        fun of(clip: EngineClip) = FadeSource(clip.durationUs, { clip.fadeInUs }, { clip.fadeOutUs })
    }
}

/**
 * Darkens a clip's frames to black at its fades. Frames arrive with timeline
 * times, in the preview and in the export alike, so the clip's position is
 * the frame time minus where the clip starts on the timeline,
 * [timelineStartUs].
 */
@OptIn(UnstableApi::class)
internal class FadeToBlack(private val fades: FadeSource, private val timelineStartUs: Long) : RgbMatrix {
    private val matrix = FloatArray(16).apply { this[15] = 1f }

    override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
        val gain = fadeGain(presentationTimeUs - timelineStartUs, fades.durationUs, fades.inUs(), fades.outUs())
        matrix[0] = gain
        matrix[5] = gain
        matrix[10] = gain
        return matrix
    }
}

/** The video effect for the fades of [this] clip, placed at [timelineStartUs]; null without fades. */
@OptIn(UnstableApi::class)
internal fun EngineClip.fadeEffect(timelineStartUs: Long): Effect? =
    if (hasFades) FadeToBlack(FadeSource.of(this), timelineStartUs) else null

/** Where each of [clips] starts when they play back to back from 0. */
internal fun timelineStarts(clips: List<EngineClip>): LongArray =
    LongArray(clips.size + 1).also { starts ->
        for (i in clips.indices) starts[i + 1] = starts[i] + clips[i].durationUs
    }
