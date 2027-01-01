package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.LiveClip

/** The counts of a live-params push differ from the loaded clips. */
internal class LiveParamsMismatch(message: String) : IllegalStateException(message)

/**
 * The values of the preview that change while it plays, per clip: sound gains, filters, color adjustments,
 * fades and transition spans. Their effects and processors read them on every buffer or frame, so a change
 * shows without loading the clips again. They are replaced as a whole, through one volatile snapshot.
 */
internal class LiveEffectStore {
    /** What [update] changed: the scrubbing player must hear of [filters] and [adjusts]; a paused frame is redrawn for a [visual] change (anything but the sound). */
    data class Change(val filters: Boolean, val adjusts: Boolean, val visual: Boolean)

    private class Snapshot(val clips: List<LiveClip>, val audios: List<LiveClip>, val muted: Boolean)

    @Volatile
    private var snapshot = Snapshot(emptyList(), emptyList(), muted = false)

    /** Takes every value from the freshly loaded [clips] and [audios]; the mute stays as it was. */
    fun load(clips: List<EngineClip>, audios: List<EngineClip>) {
        snapshot = Snapshot(clips.map { it.live() }, audios.map { it.live() }, snapshot.muted)
    }

    /**
     * Replaces the live values of the loaded clips and audios. Their counts must match the last [load]:
     * values for other clips would be applied to the wrong ones.
     *
     * An empty push (no clips at all) is a no-op: Dart has nothing loaded, while native keeps its last clips because
     * an empty `setClips` is ignored.
     *
     * @throws LiveParamsMismatch when a count differs.
     */
    fun update(clips: List<LiveClip>, audios: List<LiveClip>, muted: Boolean): Change {
        val current = snapshot
        if (clips.isEmpty() && audios.isEmpty()) return Change(filters = false, adjusts = false, visual = false)
        if (clips.size != current.clips.size || audios.size != current.audios.size) {
            throw LiveParamsMismatch(
                "Live params for ${clips.size} clips and ${audios.size} audios, but ${current.clips.size} and ${current.audios.size} are loaded",
            )
        }
        snapshot = Snapshot(clips, audios, muted)
        return Change(
            filters = clips.map { it.lutAsset } != current.clips.map { it.lutAsset },
            adjusts = clips.map { it.adjust } != current.clips.map { it.adjust },
            visual = clips.map { it.copy(volume = 0f) } != current.clips.map { it.copy(volume = 0f) },
        )
    }

    /** LUT asset of each loaded clip, in order. */
    val filters: List<String?> get() = snapshot.clips.map { it.lutAsset }

    /** Color adjustments of each loaded clip, in order. */
    val adjusts: List<ColorAdjust> get() = snapshot.clips.map { it.adjust }

    fun clipGain(index: Int): Float {
        val s = snapshot
        return if (s.muted) 0f else s.clips.getOrNull(index)?.volume ?: 1f
    }

    fun audioGain(index: Int): Float = snapshot.audios.getOrNull(index)?.volume ?: 1f

    fun audioFadeInUs(index: Int) = snapshot.audios.getOrNull(index)?.fadeInUs ?: 0L

    fun audioFadeOutUs(index: Int) = snapshot.audios.getOrNull(index)?.fadeOutUs ?: 0L

    fun filter(index: Int): String? = snapshot.clips.getOrNull(index)?.lutAsset

    fun adjust(index: Int): ColorAdjust = snapshot.clips.getOrNull(index)?.adjust ?: ColorAdjust.NEUTRAL

    fun fadeInUs(index: Int) = snapshot.clips.getOrNull(index)?.fadeInUs ?: 0L

    fun fadeOutUs(index: Int) = snapshot.clips.getOrNull(index)?.fadeOutUs ?: 0L

    fun zoomInUs(index: Int) = snapshot.clips.getOrNull(index)?.zoomInUs ?: 0L

    fun zoomOutUs(index: Int) = snapshot.clips.getOrNull(index)?.zoomOutUs ?: 0L

    fun zoomInScale(index: Int) = snapshot.clips.getOrNull(index)?.zoomInScale ?: 1f

    fun zoomOutScale(index: Int) = snapshot.clips.getOrNull(index)?.zoomOutScale ?: 1f

    fun blurInUs(index: Int) = snapshot.clips.getOrNull(index)?.blurInUs ?: 0L

    fun blurOutUs(index: Int) = snapshot.clips.getOrNull(index)?.blurOutUs ?: 0L

    fun steadyBlur(index: Int) = snapshot.clips.getOrNull(index)?.steadyBlur ?: false

    private fun EngineClip.live() = LiveClip(
        volume = volume,
        lutAsset = lutAsset,
        adjust = adjust,
        fadeInUs = fadeInUs,
        fadeOutUs = fadeOutUs,
        zoomInUs = zoomInUs,
        zoomInScale = zoomInScale,
        zoomOutUs = zoomOutUs,
        zoomOutScale = zoomOutScale,
        blurInUs = blurInUs,
        blurOutUs = blurOutUs,
        steadyBlur = steadyBlur,
    )
}
