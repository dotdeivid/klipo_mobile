package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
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

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        if (videoSize.width == 0 || videoSize.height == 0) return
        // videoSize is already rotated; the decoder writes unrotated buffers.
        val rotation = player.videoFormat?.rotationDegrees ?: 0
        val quarterTurn = rotation == 90 || rotation == 270
        surface.setBufferSize(
            if (quarterTurn) videoSize.height else videoSize.width,
            if (quarterTurn) videoSize.width else videoSize.height,
        )
        // Resizing may replace the surface.
        attachSurface()
        listener.onVideoGeometry(
            VideoGeometry(
                width = videoSize.width,
                height = videoSize.height,
                rotationCorrectionDegrees = if (surface.handlesRotation) 0 else rotation,
                pixelAspectRatio = videoSize.pixelWidthHeightRatio,
            ),
        )
    }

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
        old.release()
        prewarming = false
        player = buildPlayer()
        player.addListener(this)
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
