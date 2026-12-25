package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.klipo.klipo_mobile.engine.EngineClip

/**
 * The audios at their timeline starts, with silence in every gap (also
 * before the first one); only their sound is read (the sound of a video,
 * when the audio was taken from one). Shared by the preview and the export,
 * which differ in the audio effects and in whether the item declares its
 * duration. [audioEffects] gets the index among the audios, gaps not counted.
 */
@OptIn(UnstableApi::class)
internal fun buildAudioSequence(
    audios: List<EngineClip>,
    declareDuration: Boolean,
    audioEffects: (index: Int, audio: EngineClip) -> List<AudioProcessor>,
): EditedMediaItemSequence {
    val builder = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
    var endUs = 0L
    audios.forEachIndexed { index, audio ->
        // addGap takes microseconds, whatever its KDoc says.
        if (audio.timelineStartUs > endUs) builder.addGap(audio.timelineStartUs - endUs)
        builder.addItem(
            audio.editedItem(declareDuration = declareDuration)
                .setRemoveVideo(true)
                .setEffects(Effects(audioEffects(index, audio), emptyList()))
                .build(),
        )
        endUs = maxOf(endUs, audio.timelineStartUs) + audio.durationUs
    }
    return builder.build()
}
