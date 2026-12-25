package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.klipo.klipo_mobile.engine.EngineClip

/**
 * The audios back to back from the start; only their sound is read (the
 * sound of a video, when the audio was taken from one). Shared by the preview
 * and the export, which differ in the audio effects and in whether the item
 * declares its duration.
 */
@OptIn(UnstableApi::class)
internal fun buildAudioSequence(
    audios: List<EngineClip>,
    declareDuration: Boolean,
    audioEffects: (index: Int, audio: EngineClip) -> List<AudioProcessor>,
): EditedMediaItemSequence {
    val items = audios.mapIndexed { index, audio ->
        audio.editedItem(declareDuration = declareDuration)
            .setRemoveVideo(true)
            .setEffects(Effects(audioEffects(index, audio), emptyList()))
            .build()
    }
    return EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO)).addItems(items).build()
}
