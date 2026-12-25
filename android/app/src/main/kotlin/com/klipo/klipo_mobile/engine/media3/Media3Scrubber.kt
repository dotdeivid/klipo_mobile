package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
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
 * The player is kept prepared between drags so the next one starts at once.
 * Main thread only.
 */
@OptIn(UnstableApi::class)
internal class Media3Scrubber(
    private val context: Context,
    private val handlesRotation: () -> Boolean,
    private val onGeometry: (VideoGeometry) -> Unit,
) {
    private var player: ExoPlayer? = null
    private var items: List<MediaItem> = emptyList()
    private var clipStartsUs = longArrayOf(0)
    private var curves = emptyList<SpeedCurve>()
    private var lastTargetUs = -1L
    private var active = false

    private val frameListener = VideoFrameMetadataListener { _, _, format, _ ->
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

    fun setClips(clips: List<EngineClip>) {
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

    /** Takes [surface] and shows the frame at [positionInClipUs] (timeline time) of [clipIndex]. */
    fun begin(surface: Surface, clipIndex: Int, positionInClipUs: Long) {
        val player = player ?: build().also { player = it }
        active = true
        lastTargetUs = -1L
        player.setVideoSurface(surface)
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

    private fun build(): ExoPlayer = ExoPlayer.Builder(context).build().apply {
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
