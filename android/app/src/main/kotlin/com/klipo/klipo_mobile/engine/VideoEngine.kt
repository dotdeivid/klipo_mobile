package com.klipo.klipo_mobile.engine

/**
 * Entry point of the native video engine. Implementations hide the media
 * framework in use: nothing outside them may depend on it.
 */
interface VideoEngine {
    /** Reads the technical description of a source video. Throws [EngineException]. */
    suspend fun probe(uri: String): MediaInfo

    /** Reads the sound of [uri]; throws [EngineException] with NO_AUDIO when it has none. */
    suspend fun probeAudio(uri: String): AudioSource

    /**
     * Loudness of the sound of [uri]: one byte (0 silent, 255 loudest peak)
     * per [stepUs] of the source. Off the main thread, cached on disk.
     */
    suspend fun audioLevels(uri: String, stepUs: Long): ByteArray

    /** Creates a preview player that renders into [surface]. */
    fun createPreview(surface: PreviewSurface, listener: PreviewListener): VideoPreview

    /**
     * Returns a JPEG thumbnail of the frame at [timeUs], with its short edge at
     * least [minShortEdgePx]. Off the main thread, cached in memory and on disk.
     * Cancelling the calling coroutine stops the work. Throws [EngineException].
     */
    suspend fun thumbnail(uri: String, timeUs: Long, minShortEdgePx: Int, exact: Boolean): ByteArray

    /**
     * Exports [clips], with [audios] mixed in from the start, to an MP4 file
     * at [outputPath], with as little
     * re-encoding as the edit allows. With a [canvas], the video is fitted
     * and centered in a frame of that shape, letterboxed in black; without
     * one, the output keeps the video's shape. Must be called from the main
     * thread. Throws [EngineException] if the sources cannot be read.
     * [overlays] are drawn over the composed frame, in order. A
     * [targetShortSide] smaller than the output's short side scales the whole
     * output down to it (never up); null keeps the native size.
     */
    suspend fun startExport(
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        canvas: CanvasAspect?,
        targetShortSide: Int?,
        overlays: List<EngineOverlay>,
        outputPath: String,
        listener: ExportListener,
    ): ExportJob

    /** Frees native resources (decoders, open files). */
    fun release()
}

/** A player for the edited sequence of clips. Must be used from the main thread. */
interface VideoPreview {
    /**
     * Replaces the clips and moves to [positionInClipUs] of [clipIndex].
     * Frames are fitted into a black canvas of [canvasAspectRatio]. [audios]
     * play back to back from the start, mixed with the sound of the clips.
     */
    fun setClips(
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        clipIndex: Int,
        positionInClipUs: Long,
        canvasAspectRatio: Double,
    )

    fun play()

    fun pause()

    fun seekTo(clipIndex: Int, positionInClipUs: Long)

    /** Optimizes the player for frequent seeks while the user drags. */
    fun setScrubbing(enabled: Boolean)

    /**
     * Changes the gain of each clip and audio of the last [setClips], and
     * mutes the clips, without interrupting playback.
     */
    fun setVolumes(volumes: List<Float>, audioVolumes: List<Float>, muted: Boolean)

    /** Stops playback and frees its decoders; [setClips] prepares it again. */
    fun releaseDecoders()

    fun release()
}

/** Receives preview events on the main thread. */
interface PreviewListener {
    fun onPlaybackState(state: PlaybackState)

    fun onVideoGeometry(geometry: VideoGeometry)

    fun onError(error: EngineException)
}

/**
 * Drawing target owned by the UI toolkit. The surface may be destroyed and
 * recreated (for example when the app goes to the background).
 */
interface PreviewSurface {
    /** Whether the surface applies the video rotation by itself. */
    val handlesRotation: Boolean

    /** The current surface; do not cache it. */
    fun current(): android.view.Surface

    /** Sets the size of the buffers the decoder writes into. */
    fun setBufferSize(width: Int, height: Int)

    fun setLifecycleCallback(callback: Callback?)

    interface Callback {
        fun onSurfaceAvailable()

        fun onSurfaceCleanup()
    }
}
