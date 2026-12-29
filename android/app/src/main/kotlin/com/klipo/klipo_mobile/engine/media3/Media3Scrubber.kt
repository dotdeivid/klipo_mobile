package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.SpeedCurve
import com.klipo.klipo_mobile.engine.VideoGeometry

/**
 * Shows frames while the user drags the timeline. A [CompositionPlayer]
 * pays a fixed cost on every seek (it flushes its whole audio and video
 * pipeline), which caps it at a few frames per second; a plain ExoPlayer in
 * scrubbing mode is several times faster. It plays the same clips, video
 * only, and renders frames as decoded: [onGeometry] reports the shape and
 * the rotation the UI must apply. Fast drags go to key frames, which decode
 * at once; slow ones to exact frames.
 *
 * Clips with a color filter or adjustments get them through the player's effect pipeline,
 * set up only when some clip has one (it costs a GL pass per frame); the
 * filter is switched when the drag moves to another clip. That pipeline
 * draws like the composition does: upright frames fitted in the canvas, at
 * the canvas size, so the UI shows them the same way.
 *
 * The player is kept prepared between drags so the next one starts at once.
 * Main thread only.
 */
@OptIn(UnstableApi::class)
internal class Media3Scrubber(
    private val context: Context,
    private val filterLuts: FilterLuts,
    private val handlesRotation: () -> Boolean,
    private val onGeometry: (VideoGeometry) -> Unit,
) {
    private var player: ExoPlayer? = null
    private var items: List<MediaItem> = emptyList()
    private var clipStartsUs = longArrayOf(0)
    private var curves = emptyList<SpeedCurve>()
    private var clips = emptyList<EngineClip>()
    /** Whether the built player has the effect pipeline set up. */
    private var withEffects = false
    /** The filter and adjustments the player currently applies; "" for none. */
    private var appliedLook: String? = null
    private var canvas = Size(1, 1)
    private var presentation: Presentation? = null
    private var lastTargetUs = -1L
    private var active = false

    private val frameListener = VideoFrameMetadataListener { _, _, format, _ ->
        if (withEffects) {
            val geometry = PreviewGeometry.canvasGeometry(canvas)
            mainHandler.post { if (active) onGeometry(geometry) }
            return@VideoFrameMetadataListener
        }
        if (format.width == 0 || format.height == 0) return@VideoFrameMetadataListener
        val rotation = format.rotationDegrees
        val quarterTurn = rotation == 90 || rotation == 270
        val ratio = if (format.pixelWidthHeightRatio > 0) format.pixelWidthHeightRatio else 1f
        val geometry = VideoGeometry(
            width = if (quarterTurn) format.height else format.width,
            height = if (quarterTurn) format.width else format.height,
            rotationCorrectionDegrees = if (handlesRotation()) 0 else rotation,
            // Pixel shape turns with the picture.
            pixelAspectRatio = if (quarterTurn) 1f / ratio else ratio,
        )
        mainHandler.post { if (active) onGeometry(geometry) }
    }

    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    fun setClips(clips: List<EngineClip>, canvas: Size) {
        this.clips = clips
        if (canvas != this.canvas || presentation == null) {
            this.canvas = canvas
            presentation = Presentation.createForWidthAndHeight(canvas.width, canvas.height, Presentation.LAYOUT_SCALE_TO_FIT)
            player?.let { if (withEffects) sendOutputResolution(it) }
        }
        // The effect pipeline can only be set up before prepare: rebuild on change.
        if (player != null && withEffects != clips.any { it.hasLook }) release()
        appliedLook = null
        items = clips.map { clip ->
            MediaItem.Builder()
                .setUri(clip.sourceUri)
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionUs(clip.startUs)
                        .setEndPositionUs(clip.endUs)
                        .build(),
                )
                .build()
        }
        curves = clips.map { it.curve }
        clipStartsUs = LongArray(clips.size + 1).also { starts ->
            for (i in clips.indices) starts[i + 1] = starts[i] + clips[i].sourceSpanUs
        }
        player?.setMediaItems(items, /* resetPosition= */ true)
    }

    /** Changes the filter (LUT asset or null) of each clip of the last [setClips]. */
    fun setFilters(lutAssets: List<String?>) {
        clips = clips.mapIndexed { i, clip -> clip.copy(lutAsset = lutAssets.getOrNull(i)) }
        // The effect pipeline can only be set up before prepare: rebuild on change.
        if (player != null && withEffects != clips.any { it.hasLook }) release()
        appliedLook = null
    }

    /** Changes the color adjustments of each clip of the last [setClips]. */
    fun setAdjusts(adjusts: List<ColorAdjust>) {
        clips = clips.mapIndexed { i, clip -> clip.copy(adjust = adjusts.getOrElse(i) { ColorAdjust.NEUTRAL }) }
        // The effect pipeline can only be set up before prepare: rebuild on change.
        if (player != null && withEffects != clips.any { it.hasLook }) release()
        appliedLook = null
    }

    /** Takes [surface] and shows the frame at [positionInClipUs] (timeline time) of [clipIndex]. */
    fun begin(surface: Surface, clipIndex: Int, positionInClipUs: Long) {
        val player = player ?: build().also { player = it }
        active = true
        lastTargetUs = -1L
        player.setVideoSurface(surface)
        // A bare Surface has no known size, which the effect pipeline needs.
        if (withEffects) sendOutputResolution(player)
        seekTo(clipIndex, positionInClipUs)
    }

    fun seekTo(clipIndex: Int, positionInClipUs: Long) {
        val player = player ?: return
        val index = clipIndex.coerceIn(0, items.size - 1)
        // This player ignores speeds: it plays the source's own time.
        val sourceOffsetUs = curves[index].sourceAt(positionInClipUs)
        val targetUs = clipStartsUs[index] + sourceOffsetUs
        val movedUs = if (lastTargetUs < 0) 0L else kotlin.math.abs(targetUs - lastTargetUs)
        lastTargetUs = targetUs
        // A key frame is close enough while the picture moves fast.
        player.setSeekParameters(if (movedUs >= FAST_MOVE_US) SeekParameters.CLOSEST_SYNC else SeekParameters.EXACT)
        applyFilterOf(index)
        player.seekTo(index, sourceOffsetUs / 1000)
    }

    /** Gives the surface back; the player stays ready for the next drag. */
    fun end() {
        active = false
        player?.clearVideoSurface()
    }

    /** Frees the decoder, e.g. for an export. */
    fun release() {
        active = false
        player?.release()
        player = null
    }

    private fun applyFilterOf(index: Int) {
        if (!withEffects) return
        val clip = clips.getOrNull(index) ?: return
        val look = "${clip.lutAsset}|${clip.adjust}"
        if (look == appliedLook) return
        appliedLook = look
        player?.setVideoEffects(listOfNotNull(clip.colorEffect(context, filterLuts, 0L, withFade = false), presentation))
    }

    private fun sendOutputResolution(player: ExoPlayer) {
        for (i in 0 until player.rendererCount) {
            if (player.getRendererType(i) != C.TRACK_TYPE_VIDEO) continue
            player.createMessage(player.getRenderer(i))
                .setType(Renderer.MSG_SET_VIDEO_OUTPUT_RESOLUTION)
                .setPayload(canvas)
                .send()
        }
    }

    private fun build(): ExoPlayer = ExoPlayer.Builder(context).build().apply {
        withEffects = clips.any { it.hasLook }
        appliedLook = null
        if (withEffects) setVideoEffects(listOfNotNull(presentation))
        trackSelectionParameters = trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
            .build()
        setVideoFrameMetadataListener(frameListener)
        setMediaItems(items)
        isScrubbingModeEnabled = true
        prepare()
    }

    private companion object {
        /** Moves between two seeks larger than this show key frames. */
        const val FAST_MOVE_US = 150_000L
    }
}
