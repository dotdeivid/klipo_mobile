package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.klipo.klipo_mobile.engine.EngineClip

/**
 * Builds the preview [Composition]: the clips in one sequence, each fitted by
 * [presentation], and the audios in a second one. Pure: it touches no player.
 * [clipGain] and [audioGain] are read while playing, so volume changes apply live,
 * and so are the fades [clipFade] and [audioFade] return: the color effect of every clip reads them, so a
 * fade added later needs no new composition.
 */
@OptIn(UnstableApi::class)
internal fun buildPreviewComposition(
    clips: List<EngineClip>,
    audios: List<EngineClip>,
    starts: LongArray,
    presentation: Presentation,
    clipGain: (Int) -> Float,
    audioGain: (Int) -> Float,
    audioFade: (Int) -> FadeSource,
    clipFade: (Int) -> FadeSource,
    clipZoom: (Int) -> ZoomSource,
    clipBlur: (Int) -> FadeSource,
    clipSteadyBlur: (Int) -> Boolean = { false },
    colorEffect: (Int) -> Effect? = { null },
): Composition {
    val items = clips.mapIndexed { index, clip ->
        clip.editedItem(declareDuration = true)
            .setEffects(
                Effects(
                    listOf(
                        stereoMix(),
                        VolumeAudioProcessor(live = true, fade = clipFade(index)) {
                            clipGain(index)
                        },
                    ),
                    // The color (filter, adjustments, vignette and fades in one pass) goes first:
                    // it colors the clip's own frames, not the canvas around them.
                    listOfNotNull(
                        colorEffect(index),
                        presentation,
                        // Always present, idle until a transition gives them a span.
                        ZoomTransition(clipZoom(index), starts[index]),
                        BlurTransition(clipBlur(index), starts[index], bypassIdle = true, steady = { clipSteadyBlur(index) }),
                    ),
                ),
            )
            .build()
    }
    // Clips without sound play silence instead of breaking the mix.
    val sequence = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_VIDEO))
        .addItems(items)
        .build()
    val sequences = buildList {
        add(sequence)
        if (audios.isNotEmpty()) {
            add(
                buildAudioSequence(audios, declareDuration = true) { index, audio ->
                    listOf(
                        stereoMix(),
                        VolumeAudioProcessor(live = true, fade = audioFade(index)) {
                            audioGain(index)
                        },
                    )
                },
            )
        }
    }
    return Composition.Builder(sequences)
        // The LUT and the adjustments do not support HDR (see FusedColor): tone-map like the export does with a
        // look, so the preview shows the same colors.
        .setHdrMode(
            if (clips.any { it.hasLook }) {
                Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL
            } else {
                Composition.HDR_MODE_KEEP_HDR
            },
        )
        .apply {
            // Only summed tracks can exceed full scale.
            if (audios.isNotEmpty()) setEffects(Effects(listOf(MasterLimiter()), emptyList()))
        }
        .build()
}

/**
 * Whether the preview composition must be rebuilt after the looks changed: its HDR mode depends on whether any clip
 * has a look, but only HDR sources are affected by it, so an SDR project never reloads. [anyHdr] is asked only
 * when the look flipped.
 */
internal fun needsHdrRebuild(builtWithLook: Boolean, withLook: Boolean, anyHdr: () -> Boolean): Boolean =
    builtWithLook != withLook && anyHdr()
