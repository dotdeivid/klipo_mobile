package com.klipo.klipo_mobile.engine

/**
 * Entry point of the native video engine. Implementations hide the media
 * framework in use: nothing outside them may depend on it.
 */
interface VideoEngine {
    /** Reads the technical description of a source video. Throws [EngineException]. */
    suspend fun probe(uri: String): MediaInfo

    /** Creates a preview player that renders into [surface]. */
    fun createPreview(surface: PreviewSurface, listener: PreviewListener): VideoPreview

    /**
     * Returns a JPEG thumbnail of the frame at [timeUs], with its short edge at
     * least [minShortEdgePx]. Off the main thread, cached in memory and on disk.
     * Cancelling the calling coroutine stops the work. Throws [EngineException].
     */
    suspend fun thumbnail(uri: String, timeUs: Long, minShortEdgePx: Int, exact: Boolean): ByteArray

    /**
     * Exports [clips] to an MP4 file at [outputPath], with as little
     * re-encoding as the edit allows. With a [canvas], the video is fitted
     * and centered in a frame of that shape, letterboxed in black; without
     * one, the output keeps the video's shape. Must be called from the main
     * thread. Throws [EngineException] if the sources cannot be read.
     */
    suspend fun startExport(
        clips: List<EngineClip>,
        canvas: CanvasAspect?,
        outputPath: String,
        listener: ExportListener,
    ): ExportJob

    /** Frees native resources (decoders, open files). */
    fun release()
}

/** A player for the edited sequence of clips. Must be used from the main thread. */
interface VideoPreview {
    /** Replaces the playlist and moves to [positionInClipUs] of [clipIndex]. */
    fun setClips(clips: List<EngineClip>, clipIndex: Int, positionInClipUs: Long)

    fun play()

    fun pause()

    fun seekTo(clipIndex: Int, positionInClipUs: Long)

    /** Optimizes the player for frequent seeks while the user drags. */
    fun setScrubbing(enabled: Boolean)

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
