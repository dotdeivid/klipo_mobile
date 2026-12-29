package com.klipo.klipo_mobile.engine.media3

import android.os.Handler
import androidx.annotation.OptIn
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.PreviewSurface

/**
 * Decides who draws on the preview surface while the user drags the
 * timeline: the [Media3Scrubber] shows the videos several times faster, and
 * the composition shows the pictures (the scrubber cannot draw them). The
 * surface takes one producer at a time, so the router hands it over when a
 * drag crosses between a video and a picture, and gives it back to the
 * composition when the drag ends. Runs on the main thread.
 */
@OptIn(UnstableApi::class)
internal class ScrubSurfaceRouter(
    private val surface: PreviewSurface,
    private val scrubber: Media3Scrubber,
    private val timeline: ClipTimeline,
    private val geometry: PreviewGeometry,
    private val main: Handler,
    private val currentSlot: () -> PreviewSlot?,
    private val currentOutputSize: () -> Size?,
) {
    /** Whether any clip can be shown by the scrubber while dragging. */
    private var canScrub = true

    /** Index of each clip in the scrubber's playlist, or -1 for pictures. */
    private var scrubIndices = IntArray(0)

    /** Whether a drag is in progress. */
    var scrubbing = false
        private set

    /** Who draws the frames while dragging: videos go to the scrubber, pictures to the composition. */
    private var producer = ScrubProducer.NONE

    private enum class ScrubProducer { NONE, SCRUBBER, COMPOSITION }

    /** Whether the current drag went over a picture. */
    private var showedPicture = false

    /** Last position asked for while scrubbing, shown exactly afterwards. */
    private var scrubTarget: Pair<Int, Long>? = null

    /** Loads the videos among [clips] into the scrubber; pictures are left to the composition. */
    fun load(clips: List<EngineClip>, size: Size) {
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
    }

    /** Maps [transform] over the clips the scrubber plays, in its playlist order. */
    fun <T> mapVideos(transform: (clipIndex: Int) -> T): List<T> =
        scrubIndices.indices.filter { scrubIndices[it] >= 0 }.map(transform)

    fun setScrubbing(enabled: Boolean) {
        if (enabled == scrubbing) return
        val slot = currentSlot()
        if (enabled) {
            if (slot == null || currentOutputSize() == null || !canScrub) return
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
            val size = currentOutputSize() ?: return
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
                    if (!scrubbing && slot === current && currentOutputSize() == size) {
                        geometry.emit(PreviewGeometry.canvasGeometry(size))
                    }
                }, GEOMETRY_FALLBACK_MS)
            }
        }
    }

    /**
     * Shows [positionInClipUs] of [clipIndex] while dragging, handing the
     * surface over when the drag crosses between a video and a picture.
     */
    fun scrubTo(clipIndex: Int, positionInClipUs: Long) {
        scrubTarget = clipIndex to positionInClipUs
        val slot = currentSlot() ?: return
        val size = currentOutputSize() ?: return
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

    /**
     * The surface came back while the scrubber was drawing: the scrubber
     * takes it again. Returns false when the composition must attach instead.
     */
    fun resumeOnSurface(): Boolean {
        if (!scrubbing || producer != ScrubProducer.SCRUBBER) return false
        val (clipIndex, offsetUs) = scrubTarget ?: (0 to 0L)
        scrubber.begin(surface.current(), scrubIndices.getOrElse(clipIndex) { 0 }.coerceAtLeast(0), offsetUs)
        return true
    }

    /** The surface is going away: the scrubber stops drawing on it. */
    fun pauseOnSurfaceLoss() {
        if (scrubbing && producer == ScrubProducer.SCRUBBER) scrubber.end()
    }

    private companion object {
        /** Wait for the composition's frame after a drag before restoring its shape. */
        const val GEOMETRY_FALLBACK_MS = 300L
    }
}
