package com.klipo.klipo_mobile.engine.media3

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

/** Where each of [clips] starts when they play back to back from 0. */
internal fun timelineStarts(clips: List<EngineClip>): LongArray =
    LongArray(clips.size + 1).also { starts ->
        for (i in clips.indices) starts[i + 1] = starts[i] + clips[i].durationUs
    }
