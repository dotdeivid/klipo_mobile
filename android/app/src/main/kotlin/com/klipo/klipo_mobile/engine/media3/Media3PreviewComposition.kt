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
 * [clipGain] and [audioGain] are read while playing, so volume changes apply live.
 */
@OptIn(UnstableApi::class)
internal fun buildPreviewComposition(
    clips: List<EngineClip>,
    audios: List<EngineClip>,
    starts: LongArray,
    presentation: Presentation,
    clipGain: (Int) -> Float,
    audioGain: (Int) -> Float,
    lutEffect: (Int) -> Effect? = { null },
): Composition {
    val items = clips.mapIndexed { index, clip ->
        clip.editedItem(declareDuration = true)
            .setEffects(
                Effects(
                    listOf(
                        stereoMix(),
                        VolumeAudioProcessor(live = true, fade = clip.takeIf { it.hasFades }) {
                            clipGain(index)
                        },
                    ),
                    // The filter goes first: it colors the clip's own frames, not the canvas around them.
                    listOfNotNull(lutEffect(index), presentation, clip.fadeEffect(starts[index])),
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
                        VolumeAudioProcessor(live = true, fade = audio.takeIf { it.hasFades }) {
                            audioGain(index)
                        },
                    )
                },
            )
        }
    }
    return Composition.Builder(sequences)
        .apply {
            // Only summed tracks can exceed full scale.
            if (audios.isNotEmpty()) setEffects(Effects(listOf(MasterLimiter()), emptyList()))
        }
        .build()
}
