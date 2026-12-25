package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.PreviewSurface
import com.klipo.klipo_mobile.engine.VideoGeometry
import com.klipo.klipo_mobile.engine.VideoPreview

/**
 * Plays the clip sequence as an ExoPlayer playlist of clipped media items.
 * Positions are reported per clip; mapping to the timeline is done in Dart.
 */
@OptIn(UnstableApi::class)
internal class Media3Preview(
    private val context: Context,
    private val surface: PreviewSurface,
    private val listener: PreviewListener,
) : VideoPreview, Player.Listener, PreviewSurface.Callback {

    private var prewarming = true

    private var lastGeometry: VideoGeometry? = null

    /** Last frame shape seen on the playback thread. */
    @Volatile private var frameShape: FrameShape? = null

    /**
     * Geometry comes from the format of each frame about to be rendered, so
     * it always matches what is on screen. Player-level size and format
     * events cannot be paired reliably at clip transitions: a pre-warmed
     * decoder reports them out of order with the media item change.
     */
    private val frameListener = VideoFrameMetadataListener { _, _, format, _ ->
        val shape = FrameShape(
            format.width,
            format.height,
            format.rotationDegrees,
            if (format.pixelWidthHeightRatio > 0) format.pixelWidthHeightRatio else 1f,
        )
        if (shape != frameShape) {
            frameShape = shape
            handler.post { applyShape(shape) }
        }
    }

    private var player = buildPlayer()
    private val handler = Handler(Looper.getMainLooper())
    private var attachedSurface: Surface? = null
    private var released = false

    private val positionTicker = object : Runnable {
        override fun run() {
            emitState()
            if (player.isPlaying) handler.postDelayed(this, POSITION_TICK_MS)
        }
    }

    init {
        player.addListener(this)
        player.setVideoFrameMetadataListener(frameListener)
        surface.setLifecycleCallback(this)
        attachSurface()
    }

    override fun setClips(clips: List<EngineClip>, clipIndex: Int, positionInClipUs: Long) {
        val items = clips.map { clip ->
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
        player.setMediaItems(items, clipIndex, positionInClipUs / 1000)
        player.prepare()
    }

    override fun play() {
        if (player.playbackState == Player.STATE_ENDED) player.seekTo(0, 0)
        player.play()
    }

    override fun pause() {
        player.pause()
    }

    override fun seekTo(clipIndex: Int, positionInClipUs: Long) {
        player.seekTo(clipIndex, positionInClipUs / 1000)
        emitState()
    }

    override fun setScrubbing(enabled: Boolean) {
        // Exact seeks; audio is disabled while scrubbing (Media3 defaults).
        player.setScrubbingModeEnabled(enabled)
    }

    override fun releaseDecoders() {
        // Hardware decoders are scarce: the export needs them.
        player.stop()
    }

    override fun release() {
        if (released) return
        released = true
        handler.removeCallbacks(positionTicker)
        surface.setLifecycleCallback(null)
        player.removeListener(this)
        player.clearVideoFrameMetadataListener(frameListener)
        player.release()
    }

    // PreviewSurface.Callback

    override fun onSurfaceAvailable() {
        attachedSurface = null
        attachSurface()
    }

    override fun onSurfaceCleanup() {
        attachedSurface = null
        player.clearVideoSurface()
    }

    // Player.Listener

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        handler.removeCallbacks(positionTicker)
        if (isPlaying) handler.post(positionTicker) else emitState()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        emitState()
    }

    override fun onPositionDiscontinuity(
        oldPosition: Player.PositionInfo,
        newPosition: Player.PositionInfo,
        reason: Int,
    ) {
        emitState()
    }

    private fun applyShape(shape: FrameShape) {
        if (released || shape.width == 0 || shape.height == 0) return
        val quarterTurn = shape.rotation == 90 || shape.rotation == 270
        val geometry = VideoGeometry(
            width = if (quarterTurn) shape.height else shape.width,
            height = if (quarterTurn) shape.width else shape.height,
            rotationCorrectionDegrees = if (surface.handlesRotation) 0 else shape.rotation,
            // Pixel shape turns with the picture.
            pixelAspectRatio = if (quarterTurn) 1f / shape.pixelAspectRatio else shape.pixelAspectRatio,
        )
        if (geometry == lastGeometry) return
        lastGeometry = geometry
        // The decoder writes unrotated buffers. Same buffer size (e.g. a
        // landscape and a rotated portrait video) keeps the surface, so the
        // switch does not blink.
        surface.setBufferSize(shape.width, shape.height)
        attachSurface()
        listener.onVideoGeometry(geometry)
    }

    private data class FrameShape(
        val width: Int,
        val height: Int,
        val rotation: Int,
        val pixelAspectRatio: Float,
    )

    override fun onPlayerError(error: PlaybackException) {
        if (prewarming && error.errorCode == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED) {
            // The device cannot run a second decoder for this video (e.g. 4K):
            // continue without pre-warming.
            rebuildWithoutPrewarming()
            return
        }
        val code = when (error.errorCode) {
            PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> EngineErrorCode.PERMISSION_LOST
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
            -> EngineErrorCode.UNSUPPORTED_FILE
            else -> EngineErrorCode.PLAYBACK_FAILED
        }
        listener.onError(EngineException(code, error.message ?: error.errorCodeName, error))
    }

    /**
     * Pre-warming decodes the next playlist item ahead with a second decoder,
     * so jumping over a deleted section does not stall playback.
     */
    private fun buildPlayer(): ExoPlayer = ExoPlayer.Builder(
        context,
        DefaultRenderersFactory(context).experimentalSetEnableMediaCodecVideoRendererPrewarming(prewarming),
    ).build()

    private fun rebuildWithoutPrewarming() {
        val old = player
        val items = List(old.mediaItemCount) { old.getMediaItemAt(it) }
        val index = old.currentMediaItemIndex
        val positionMs = old.currentPosition
        val playWhenReady = old.playWhenReady
        old.removeListener(this)
        old.clearVideoFrameMetadataListener(frameListener)
        old.release()
        prewarming = false
        player = buildPlayer()
        player.addListener(this)
        player.setVideoFrameMetadataListener(frameListener)
        frameShape = null
        attachedSurface = null
        attachSurface()
        if (items.isEmpty()) return
        player.setMediaItems(items, index, positionMs)
        player.playWhenReady = playWhenReady
        player.prepare()
    }

    private fun attachSurface() {
        val current = surface.current()
        if (current !== attachedSurface) {
            attachedSurface = current
            player.setVideoSurface(current)
        }
    }

    private fun emitState() {
        if (released) return
        listener.onPlaybackState(
            PlaybackState(
                isPlaying = player.isPlaying,
                clipIndex = player.currentMediaItemIndex,
                positionInClipUs = player.currentPosition * 1000,
                ended = player.playbackState == Player.STATE_ENDED,
            ),
        )
    }

    private companion object {
        const val POSITION_TICK_MS = 33L
    }
}
