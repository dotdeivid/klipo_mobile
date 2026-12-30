package com.klipo.klipo_mobile.engine

/*
 * The native video engine is split by role, so each caller depends only on what it uses. Implementations hide the
 * media framework in use: nothing outside them may depend on it. [VideoEngine] is the whole, built once by the
 * Application (the composition root).
 */

/** Reads what a source file contains. Everything here runs off the main thread. */
interface MediaInspector {
    /** Reads the technical description of a source video. Throws [EngineException]. */
    suspend fun probe(uri: String): MediaInfo

    /** Reads the sound of [uri]; throws [EngineException] with NO_AUDIO when it has none. */
    suspend fun probeAudio(uri: String): AudioSource

    /**
     * Loudness of the sound of [uri]: one byte (0 silent, 255 loudest peak)
     * per [stepUs] of the source. Off the main thread, cached on disk.
     */
    suspend fun audioLevels(uri: String, stepUs: Long): ByteArray

    /**
     * Estimated video bitrate, in bits per second, of an export of [clips] at [frameRate] (30 or 60) with the
     * output [pixelRatio], for each [ExportQuality] in order: the export's own rule, averaged by clip duration.
     * Off the main thread. Throws [EngineException] if a source cannot be read.
     */
    suspend fun estimateBitrates(clips: List<EngineClip>, pixelRatio: Double, frameRate: Int): List<Int>
}

/** Pictures of a video's frames. */
interface ThumbnailService {
    /**
     * Returns a thumbnail of the frame at [timeUs] (JPEG, or PNG when it has transparency), with its short edge at
     * least [minShortEdgePx]. Off the main thread, cached in memory and on disk.
     * Cancelling the calling coroutine stops the work. Throws [EngineException].
     */
    suspend fun thumbnail(uri: String, timeUs: Long, minShortEdgePx: Int, exact: Boolean): ByteArray

    /**
     * Saves the exact frame of video [uri] at [timeUs] as a full-resolution,
     * upright JPEG in the private frames directory and returns its file:// URI.
     * Throws [EngineException].
     */
    suspend fun extractFrame(uri: String, timeUs: Long): String
}

/** The private files the app keeps for saved projects (frames, voice-overs). */
interface PrivateFiles {
    /**
     * Deletes the saved frames, and the files of every directory added with
     * [registerPrivateDirectory], whose URI is not in [usedUris] (see
     * [FrameStore.deleteUnused]).
     */
    suspend fun deleteUnusedFrames(usedUris: List<String>)

    /**
     * Makes [directory] part of what [deleteUnusedFrames] cleans: the private
     * files a feature keeps for saved projects live as long as a project
     * references them. Registering the same directory again changes nothing.
     */
    fun registerPrivateDirectory(directory: java.io.File)
}

/** Creates the live preview. */
interface PreviewFactory {
    /** Creates a preview player that renders into [surface]. */
    fun createPreview(surface: PreviewSurface, listener: PreviewListener): VideoPreview
}

/** Writes the edit to a file. */
interface ExportRunner {
    /**
     * Exports [clips], with [audios] mixed in from the start, to an MP4 file
     * at [outputPath], with as little re-encoding as the edit allows. [frame]
     * is the size of the frame to write (canvas, placements and reduction
     * already worked out by the caller); null writes the video as is, which
     * allows copying its streams. Must be called from the main thread. Throws
     * [EngineException] if the sources cannot be read.
     * [options] set the highest frame rate and the bitrate level.
     * [overlays] are drawn over the composed frame, in order.
     */
    suspend fun startExport(
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        frame: OutputFrame?,
        options: ExportOptions,
        overlays: List<EngineOverlay>,
        outputPath: String,
        listener: ExportListener,
    ): ExportJob

    /**
     * Saves only the sound of [audios], mixed from the start of the timeline, as AAC in an .m4a at [outputPath].
     * Must be called from the main thread. Throws [EngineException] if the sources cannot be read.
     */
    suspend fun startAudioExport(
        audios: List<EngineClip>,
        outputPath: String,
        listener: ExportListener,
    ): ExportJob

    /**
     * The batch of [startExport] calls is over: what they shared (such as the overlays' decoded bitmaps, kept across
     * the targets of one batch) can be freed once the last job lets go of it.
     */
    fun endExportBatch() {}
}

/** The whole engine: every role, plus the memory and lifetime hooks of the process that owns it. */
interface VideoEngine : MediaInspector, ThumbnailService, PrivateFiles, PreviewFactory, ExportRunner {
    /** Drops in-memory caches that can be rebuilt (the system is short of memory); never what a running export holds. */
    fun trimMemory() {}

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
     * Changes what varies while playing, without interrupting it: [clips] and [audios] hold one entry per clip
     * and audio of the last [setClips] (a different count is rejected with [IllegalArgumentException]), and
     * [muted] silences the clips (not the audios).
     */
    fun setLiveParams(clips: List<LiveClip>, audios: List<LiveClip>, muted: Boolean)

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
