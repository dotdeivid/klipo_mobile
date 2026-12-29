package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip

/**
 * The values of the preview that change while it plays, per clip: sound
 * gains, filters, color adjustments, fades and transition spans. Their
 * effects and processors read them on every buffer or frame, so a change
 * shows without loading the clips again; each group is replaced as a whole.
 */
internal class LiveEffectStore {
    /** Gain of each clip's and audio's sound, read live by its processor. */
    @Volatile
    private var gains = Gains(FloatArray(0), FloatArray(0), muted = false)

    /** LUT asset of each clip's filter, read live by its effect on every frame. */
    @Volatile
    private var filters: Array<String?> = emptyArray()

    /** Color adjustments of each clip, read live by their effects on every frame. */
    @Volatile
    private var adjusts: Array<ColorAdjust> = emptyArray()

    /** Fade in and out of each clip, in microseconds, read live by its fade effect and processor. */
    @Volatile
    private var fades = Fades(LongArray(0), LongArray(0))

    /** Zoom and blur of each clip's transitions, read live by their effects on every frame. */
    @Volatile
    private var spans = Spans(LongArray(0), LongArray(0), LongArray(0), LongArray(0))

    /** Takes every value from the freshly loaded [clips] and [audios]; the mute stays as it was. */
    fun load(clips: List<EngineClip>, audios: List<EngineClip>) {
        gains = Gains(
            FloatArray(clips.size) { clips[it].volume },
            FloatArray(audios.size) { audios[it].volume },
            gains.muted,
        )
        filters = Array(clips.size) { clips[it].lutAsset }
        adjusts = Array(clips.size) { clips[it].adjust }
        fades = Fades(
            LongArray(clips.size) { clips[it].fadeInUs },
            LongArray(clips.size) { clips[it].fadeOutUs },
        )
        spans = Spans(
            LongArray(clips.size) { clips[it].zoomInUs },
            LongArray(clips.size) { clips[it].zoomOutUs },
            LongArray(clips.size) { clips[it].blurInUs },
            LongArray(clips.size) { clips[it].blurOutUs },
        )
    }

    fun setVolumes(volumes: List<Float>, audioVolumes: List<Float>, muted: Boolean) {
        gains = Gains(volumes.toFloatArray(), audioVolumes.toFloatArray(), muted)
    }

    fun setFilters(lutAssets: List<String?>) {
        filters = lutAssets.toTypedArray()
    }

    fun setAdjusts(adjusts: List<ColorAdjust>) {
        this.adjusts = adjusts.toTypedArray()
    }

    fun setFades(fadeInsUs: List<Long>, fadeOutsUs: List<Long>) {
        fades = Fades(fadeInsUs.toLongArray(), fadeOutsUs.toLongArray())
    }

    fun setTransitionSpans(
        zoomInsUs: List<Long>,
        zoomOutsUs: List<Long>,
        blurInsUs: List<Long>,
        blurOutsUs: List<Long>,
    ) {
        spans = Spans(zoomInsUs.toLongArray(), zoomOutsUs.toLongArray(), blurInsUs.toLongArray(), blurOutsUs.toLongArray())
    }

    fun clipGain(index: Int) = gains.clip(index)

    fun audioGain(index: Int) = gains.audio(index)

    fun filter(index: Int): String? = filters.getOrNull(index)

    fun adjust(index: Int): ColorAdjust = adjusts.getOrElse(index) { ColorAdjust.NEUTRAL }

    fun fadeInUs(index: Int) = fades.inUs(index)

    fun fadeOutUs(index: Int) = fades.outUs(index)

    fun zoomInUs(index: Int) = spans.zoomInUs(index)

    fun zoomOutUs(index: Int) = spans.zoomOutUs(index)

    fun blurInUs(index: Int) = spans.blurInUs(index)

    fun blurOutUs(index: Int) = spans.blurOutUs(index)

    private class Spans(val zoomIns: LongArray, val zoomOuts: LongArray, val blurIns: LongArray, val blurOuts: LongArray) {
        fun zoomInUs(index: Int) = zoomIns.getOrElse(index) { 0L }
        fun zoomOutUs(index: Int) = zoomOuts.getOrElse(index) { 0L }
        fun blurInUs(index: Int) = blurIns.getOrElse(index) { 0L }
        fun blurOutUs(index: Int) = blurOuts.getOrElse(index) { 0L }
    }

    private class Fades(val ins: LongArray, val outs: LongArray) {
        fun inUs(index: Int) = ins.getOrElse(index) { 0L }
        fun outUs(index: Int) = outs.getOrElse(index) { 0L }
    }

    private class Gains(val clips: FloatArray, val audios: FloatArray, val muted: Boolean) {
        fun clip(index: Int) = if (muted) 0f else clips.getOrElse(index) { 1f }
        fun audio(index: Int) = audios.getOrElse(index) { 1f }
    }
}
