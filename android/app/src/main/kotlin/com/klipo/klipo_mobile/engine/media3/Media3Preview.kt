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
import com.klipo.klipo_mobile.engine.LiveClip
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
    private val filterLuts: FilterLuts,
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
        filterLuts,
        handlesRotation = { surface.handlesRotation },
        onGeometry = geometry::emit,
    )

    private val router = ScrubSurfaceRouter(
        surface,
        scrubber,
        timeline,
        geometry,
        main,
        currentSlot = { slot },
        currentOutputSize = { outputSize },
    )

    /** When the last automatic recovery happened, to avoid retry loops. */
    private var lastRecoveryMs = 0L

    /** What changes live while playing (see [setLiveParams]). */
    private val live = LiveEffectStore()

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
        live.load(clips, audios)
        val starts = timelineStarts(clips)
        timeline.starts = starts
        router.load(clips, size)
        if (size != outputSize) {
            outputSize = size
            surface.setBufferSize(size.width, size.height)
        }
        val composition = buildPreviewComposition(
            clips,
            audios,
            starts,
            presentation,
            clipGain = { live.clipGain(it) },
            audioGain = { live.audioGain(it) },
            // Read [live] on every frame, not once: setLiveParams replaces it.
            clipZoom = { index ->
                ZoomSource(
                    FadeSource(clips[index].durationUs, { live.zoomInUs(index) }, { live.zoomOutUs(index) }),
                    { live.zoomInScale(index) },
                    { live.zoomOutScale(index) },
                )
            },
            clipBlur = { index -> FadeSource(clips[index].durationUs, { live.blurInUs(index) }, { live.blurOutUs(index) }) },
            clipFade = { index -> FadeSource(clips[index].durationUs, { live.fadeInUs(index) }, { live.fadeOutUs(index) }) },
            // Every clip gets the live color pass, so a filter, an adjustment or a fade never reloads. Deliberate
            // trade-off: skipping the full-screen pass for clips that are neutral now would change the effect list,
            // and CompositionPlayer would then rebuild the composition (a visible reload) the moment a filter or
            // adjustment is first applied. The pass is cheap when neutral; the LUT texture is held only while used.
            colorEffect = { index ->
                FusedColor(
                    lut = { live.filter(index) },
                    adjust = { live.adjust(index) },
                    fade = FadeSource(clips[index].durationUs, { live.fadeInUs(index) }, { live.fadeOutUs(index) }),
                    timelineStartUs = starts[index],
                    context = context,
                    filterLuts = filterLuts,
                )
            },
        )
        this.composition = composition
        start(composition, timeline.globalMs(clipIndex, positionInClipUs))
        if (router.scrubbing) {
            // A trim drag plays the clip's whole range in the scrubber too.
            router.scrubTo(clipIndex, positionInClipUs)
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
        if (router.scrubbing) {
            router.scrubTo(clipIndex, positionInClipUs)
            return
        }
        val positionMs = timeline.globalMs(clipIndex, positionInClipUs)
        slot?.exec {
            clearRedrawAnchor()
            player.seekTo(positionMs)
            emitState()
        }
    }

    override fun setScrubbing(enabled: Boolean) = router.setScrubbing(enabled)

    override fun setLiveParams(clips: List<LiveClip>, audios: List<LiveClip>, muted: Boolean) {
        val change = live.update(clips, audios, muted)
        if (change.filters) {
            // Decoded here, so the GL thread only uploads them.
            clips.forEach { clip -> clip.lutAsset?.let { filterLuts.bitmap(context, it) } }
            val assets = live.filters
            scrubber.setFilters(router.mapVideos { assets.getOrNull(it) })
        }
        if (change.adjusts) {
            val adjusts = live.adjusts
            scrubber.setAdjusts(router.mapVideos { adjusts.getOrNull(it) ?: ColorAdjust.NEUTRAL })
        }
        if (change.visual) redrawPaused()
    }

    /**
     * A paused player shows its last frame until asked for a new one, and
     * ignores a seek to the millisecond it is at: seeking 1 ms away draws
     * the same frame again, with what changed live (a filter, a fade).
     */
    /** Redraws the paused frame so a change to a live value (filter, adjustment, fade) shows. */
    private fun redrawPaused() {
        if (!playWhenReady && !router.scrubbing) slot?.exec { redraw() }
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
        if (router.resumeOnSurface()) return
        val size = outputSize ?: return
        slot?.exec { attach(current, size) }
    }

    override fun onSurfaceCleanup() {
        router.pauseOnSurfaceLoss()
        slot?.detachNow()
    }

    /** Plays [composition] on a new player, from [positionMs]. */
    private fun start(composition: Composition, positionMs: Long) {
        val previous = slot
        previous?.release()
        val size = outputSize ?: return
        val output = surface.current()
        val playWhenReady = playWhenReady
        val attach = !router.scrubbing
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
    }
}
