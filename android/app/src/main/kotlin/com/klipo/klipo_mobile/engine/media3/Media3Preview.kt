package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.PreviewSurface
import com.klipo.klipo_mobile.engine.VideoPreview

/**
 * Plays the clips as a Media3 [Composition], the same model the export uses,
 * so audio mixing and effects can be previewed exactly as they will be saved.
 *
 * Each frame is fitted into the canvas by the GPU pipeline (which also applies
 * the source rotation), so the texture always has the canvas shape. The
 * player has one timeline for the whole composition; positions are converted
 * to and from (clip index, offset), which is what the Dart side works with.
 *
 * Audios play in a second sequence, mixed with the sound of the clips.
 * Volumes change live: each clip's and audio's sound goes through a
 * processor that reads its gain on every buffer; muting the clips sets their
 * gains to zero, so the audios keep playing.
 *
 * While the user drags the timeline, a [Media3Scrubber] takes the surface:
 * it shows frames several times faster. When the drag ends the composition
 * seeks to the final frame and takes the surface back; the canvas geometry
 * returns with its first frame, so the picture never shows stretched.
 *
 * Every composition gets a new [CompositionPlayer] on its own thread:
 * replacing the composition of a live player can leave it in a permanent
 * error, and releasing a player can block its thread for a second. The old
 * player is released on its own thread, so neither the UI nor the new player
 * wait for it. All public methods run on the main thread.
 */
@OptIn(UnstableApi::class)
internal class Media3Preview(
    private val context: Context,
    private val surface: PreviewSurface,
    private val listener: PreviewListener,
) : VideoPreview, PreviewSurface.Callback {

    private val main = Handler(Looper.getMainLooper())
    private var slot: PreviewSlot? = null
    private var composition: Composition? = null
    private var outputSize: Size? = null
    private val timeline = ClipTimeline()
    private val geometry = PreviewGeometry(listener) { released }

    private val slotHost = object : PreviewSlot.Host {
        override val main get() = this@Media3Preview.main

        override fun isLive(slot: PreviewSlot) = this@Media3Preview.slot === slot && !released

        override fun onPlaybackState(state: PlaybackState) = listener.onPlaybackState(state)

        override fun onPlayerError(error: PlaybackException, positionMs: Long) = onError(error, positionMs)
    }
    private var playWhenReady = false
    private var released = false

    private val scrubber = Media3Scrubber(
        context,
        handlesRotation = { surface.handlesRotation },
        onGeometry = geometry::emit,
    )

    /** Whether any clip can be shown by the scrubber while dragging. */
    private var canScrub = true

    /** Index of each clip in the scrubber's playlist, or -1 for pictures. */
    private var scrubIndices = IntArray(0)

    /** Whether a drag is in progress. */
    private var scrubbing = false

    /** Who draws the frames while dragging: videos go to the scrubber, pictures to the composition. */
    private var producer = ScrubProducer.NONE

    private enum class ScrubProducer { NONE, SCRUBBER, COMPOSITION }

    /** Whether the current drag went over a picture. */
    private var showedPicture = false

    /** Last position asked for while scrubbing, shown exactly afterwards. */
    private var scrubTarget: Pair<Int, Long>? = null

    /** When the last automatic recovery happened, to avoid retry loops. */
    private var lastRecoveryMs = 0L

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

    init {
        surface.setLifecycleCallback(this)
    }

    override fun setClips(
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        clipIndex: Int,
        positionInClipUs: Long,
        canvasAspectRatio: Double,
    ) {
        if (clips.isEmpty()) return
        val size = PreviewGeometry.canvasSize(canvasAspectRatio)
        val presentation = Presentation.createForWidthAndHeight(
            size.width,
            size.height,
            Presentation.LAYOUT_SCALE_TO_FIT,
        )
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
        val starts = timelineStarts(clips)
        timeline.starts = starts
        // The scrubber's player cannot draw pictures on a surface: dragging
        // over a picture shows the composition instead.
        val videos = clips.indices.filterNot { clips[it].isImage }
        scrubIndices = IntArray(clips.size) { -1 }.also { indices ->
            videos.forEachIndexed { scrubIndex, clipIndex -> indices[clipIndex] = scrubIndex }
        }
        canScrub = videos.isNotEmpty()
        scrubber.setClips(videos.map { clips[it] }, size)
        // The previous composition, and the surface it held, are replaced.
        if (producer == ScrubProducer.COMPOSITION) producer = ScrubProducer.NONE
        if (size != outputSize) {
            outputSize = size
            surface.setBufferSize(size.width, size.height)
        }
        val composition = buildPreviewComposition(
            clips,
            audios,
            starts,
            presentation,
            clipGain = { gains.clip(it) },
            audioGain = { gains.audio(it) },
            // Read [spans] on every frame, not once: setTransitionSpans replaces it.
            clipZoom = { index -> FadeSource(clips[index].durationUs, { spans.zoomInUs(index) }, { spans.zoomOutUs(index) }) },
            clipBlur = { index -> FadeSource(clips[index].durationUs, { spans.blurInUs(index) }, { spans.blurOutUs(index) }) },
            clipFade = { index -> FadeSource(clips[index].durationUs, { fades.inUs(index) }, { fades.outUs(index) }) },
            // Every clip gets a live filter, so choosing one never reloads.
            lutEffect = { index -> LiveColorLut(context) { filters.getOrNull(index) } },
            // Same for the adjustments: both read the current array on every frame.
            adjustEffects = { index ->
                listOf(
                    RgbAdjust { adjusts.getOrElse(index) { ColorAdjust.NEUTRAL } },
                    Vignette { adjusts.getOrNull(index)?.vignette ?: 0 },
                )
            },
        )
        this.composition = composition
        start(composition, timeline.globalMs(clipIndex, positionInClipUs))
        if (scrubbing) {
            // A trim drag plays the clip's whole range in the scrubber too.
            scrubTo(clipIndex, positionInClipUs)
        } else {
            geometry.emit(PreviewGeometry.canvasGeometry(size))
        }
    }

    override fun play() {
        playWhenReady = true
        slot?.exec {
            if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
            player.play()
        }
    }

    override fun pause() {
        playWhenReady = false
        slot?.exec { player.pause() }
    }

    override fun seekTo(clipIndex: Int, positionInClipUs: Long) {
        if (scrubbing) {
            scrubTo(clipIndex, positionInClipUs)
            return
        }
        val positionMs = timeline.globalMs(clipIndex, positionInClipUs)
        slot?.exec {
            clearRedrawAnchor()
            player.seekTo(positionMs)
            emitState()
        }
    }

    override fun setScrubbing(enabled: Boolean) {
        if (enabled == scrubbing) return
        val slot = slot
        if (enabled) {
            if (slot == null || outputSize == null || !canScrub) return
            scrubbing = true
            scrubTarget = null
            showedPicture = false
            // The composition already shows the current frame.
            producer = ScrubProducer.COMPOSITION
            val (clipIndex, offsetUs) = timeline.locate(slot.positionMs * 1000)
            scrubTo(clipIndex, offsetUs)
        } else {
            scrubbing = false
            val fromScrubber = producer == ScrubProducer.SCRUBBER
            if (fromScrubber) scrubber.end()
            producer = ScrubProducer.NONE
            val target = scrubTarget
            scrubTarget = null
            val size = outputSize ?: return
            val output = surface.current()
            val positionMs = target?.let { timeline.globalMs(it.first, it.second) }
            val current = slot
            current?.exec {
                clearRedrawAnchor()
                if (positionMs != null) player.seekTo(positionMs)
                attach(output, size)
                if (fromScrubber) awaitFirstFrame { geometry.emit(PreviewGeometry.canvasGeometry(size)) }
                emitState()
            }
            if (fromScrubber) {
                // The composition may not draw a new frame when it stays on the
                // scrubber's last one: restore its shape anyway.
                main.postDelayed({
                    if (!scrubbing && slot === current && outputSize == size) geometry.emit(PreviewGeometry.canvasGeometry(size))
                }, GEOMETRY_FALLBACK_MS)
            }
        }
    }

    /**
     * Shows [positionInClipUs] of [clipIndex] while dragging, handing the
     * surface over when the drag crosses between a video and a picture.
     */
    private fun scrubTo(clipIndex: Int, positionInClipUs: Long) {
        scrubTarget = clipIndex to positionInClipUs
        val slot = slot ?: return
        val size = outputSize ?: return
        val scrubIndex = scrubIndices.getOrElse(clipIndex) { -1 }
        if (scrubIndex < 0) {
            showedPicture = true
            if (producer != ScrubProducer.COMPOSITION) {
                if (producer == ScrubProducer.SCRUBBER) scrubber.end()
                producer = ScrubProducer.COMPOSITION
                val output = surface.current()
                slot.exec {
                    attach(output, size)
                    awaitFirstFrame { geometry.emit(PreviewGeometry.canvasGeometry(size)) }
                }
            }
            val positionMs = timeline.globalMs(clipIndex, positionInClipUs)
            slot.exec { player.seekTo(positionMs) }
        } else if (producer == ScrubProducer.COMPOSITION && showedPicture) {
            // Once a drag showed a picture the composition keeps the rest of
            // it: handed back to the scrubber, the paused composition is left
            // on the video's first frame when the drag ends.
            val positionMs = timeline.globalMs(clipIndex, positionInClipUs)
            slot.exec { player.seekTo(positionMs) }
        } else if (producer != ScrubProducer.SCRUBBER) {
            // The surface takes one producer at a time.
            if (producer == ScrubProducer.COMPOSITION) slot.detachNow()
            producer = ScrubProducer.SCRUBBER
            scrubber.begin(surface.current(), scrubIndex, positionInClipUs)
        } else {
            scrubber.seekTo(scrubIndex, positionInClipUs)
        }
    }

    override fun setVolumes(volumes: List<Float>, audioVolumes: List<Float>, muted: Boolean) {
        gains = Gains(volumes.toFloatArray(), audioVolumes.toFloatArray(), muted)
    }

    override fun setFilters(lutAssets: List<String?>) {
        // Decoded here, so the GL thread only uploads them.
        lutAssets.forEach { asset -> asset?.let { FilterLuts.bitmap(context, it) } }
        filters = lutAssets.toTypedArray()
        scrubber.setFilters(scrubIndices.indices.filter { scrubIndices[it] >= 0 }.map { lutAssets.getOrNull(it) })
        redrawPaused()
    }

    override fun setAdjusts(adjusts: List<ColorAdjust>) {
        this.adjusts = adjusts.toTypedArray()
        scrubber.setAdjusts(scrubIndices.indices.filter { scrubIndices[it] >= 0 }.map { adjusts.getOrNull(it) ?: ColorAdjust.NEUTRAL })
        redrawPaused()
    }

    override fun setFades(fadeInsUs: List<Long>, fadeOutsUs: List<Long>) {
        fades = Fades(fadeInsUs.toLongArray(), fadeOutsUs.toLongArray())
        redrawPaused()
    }

    override fun setTransitionSpans(
        zoomInsUs: List<Long>,
        zoomOutsUs: List<Long>,
        blurInsUs: List<Long>,
        blurOutsUs: List<Long>,
    ) {
        spans = Spans(zoomInsUs.toLongArray(), zoomOutsUs.toLongArray(), blurInsUs.toLongArray(), blurOutsUs.toLongArray())
        redrawPaused()
    }

    /**
     * A paused player shows its last frame until asked for a new one, and
     * ignores a seek to the millisecond it is at: seeking 1 ms away draws
     * the same frame again, with what changed live (a filter, a fade).
     */
    /** Redraws the paused frame so a change to a live value (filter, adjustment, fade) shows. */
    private fun redrawPaused() {
        if (!playWhenReady && !scrubbing) slot?.exec { redraw() }
    }

    override fun releaseDecoders() {
        // Hardware decoders are scarce: the export needs them.
        playWhenReady = false
        scrubber.release()
        slot?.exec { player.stop() }
    }

    override fun release() {
        if (released) return
        released = true
        surface.setLifecycleCallback(null)
        scrubber.release()
        slot?.release()
        slot = null
    }

    // PreviewSurface.Callback

    override fun onSurfaceAvailable() {
        val current = surface.current()
        if (scrubbing && producer == ScrubProducer.SCRUBBER) {
            val (clipIndex, offsetUs) = scrubTarget ?: (0 to 0L)
            scrubber.begin(current, scrubIndices.getOrElse(clipIndex) { 0 }.coerceAtLeast(0), offsetUs)
            return
        }
        val size = outputSize ?: return
        slot?.exec { attach(current, size) }
    }

    override fun onSurfaceCleanup() {
        if (scrubbing && producer == ScrubProducer.SCRUBBER) scrubber.end()
        slot?.detachNow()
    }

    /** Plays [composition] on a new player, from [positionMs]. */
    private fun start(composition: Composition, positionMs: Long) {
        val previous = slot
        previous?.release()
        val size = outputSize ?: return
        val output = surface.current()
        val playWhenReady = playWhenReady
        val attach = !scrubbing
        slot = PreviewSlot(context, previous, timeline, slotHost).apply {
            exec {
                if (attach) attach(output, size)
                player.setComposition(composition, positionMs)
                player.playWhenReady = playWhenReady
                player.prepare()
            }
        }
    }

    /** Runs on the main thread, with errors from the current player only. */
    private fun onError(error: PlaybackException, positionMs: Long) {
        // A CompositionPlayer never leaves the error state: replace it once
        // and continue where it was. Repeated failures reach the user.
        val composition = composition
        val now = SystemClock.elapsedRealtime()
        if (composition != null && now - lastRecoveryMs > RECOVERY_WINDOW_MS) {
            lastRecoveryMs = now
            playWhenReady = false
            start(composition, positionMs)
            return
        }
        val code = when (error.errorCode) {
            // A deleted file and a revoked access look alike to the user.
            PlaybackException.ERROR_CODE_IO_NO_PERMISSION,
            PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND,
            -> EngineErrorCode.PERMISSION_LOST
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
            -> EngineErrorCode.UNSUPPORTED_FILE
            else -> EngineErrorCode.PLAYBACK_FAILED
        }
        listener.onError(EngineException(code, error.message ?: error.errorCodeName, error))
    }


    private companion object {
        const val RECOVERY_WINDOW_MS = 2000L

        /** Wait for the composition's frame after a drag before restoring its shape. */
        const val GEOMETRY_FALLBACK_MS = 300L
    }
}
