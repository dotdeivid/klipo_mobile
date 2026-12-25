package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.CompositionPlayer
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.PreviewSurface
import com.klipo.klipo_mobile.engine.VideoGeometry
import com.klipo.klipo_mobile.engine.VideoPreview
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt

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
    private var slot: Slot? = null
    private var composition: Composition? = null
    private var outputSize: Size? = null
    private var lastGeometry: VideoGeometry? = null
    private var playWhenReady = false
    private var released = false

    private val scrubber = Media3Scrubber(
        context,
        handlesRotation = { surface.handlesRotation },
        onGeometry = ::emitGeometry,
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

    /** Timeline start of each clip, plus the total duration at the end. */
    @Volatile
    private var clipStartsUs = longArrayOf(0)

    /** Gain of each clip's and audio's sound, read live by its processor. */
    @Volatile
    private var gains = Gains(FloatArray(0), FloatArray(0), muted = false)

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
        val size = canvasSize(canvasAspectRatio)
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
        val starts = timelineStarts(clips)
        val items = clips.mapIndexed { index, clip ->
            clip.editedItem(declareDuration = true)
                .setEffects(
                    Effects(
                        listOf(
                            stereoMix(),
                            VolumeAudioProcessor(live = true, fade = clip.takeIf { it.hasFades }) {
                                gains.clip(index)
                            },
                        ),
                        listOfNotNull(presentation, clip.fadeEffect(starts[index])),
                    ),
                )
                .build()
        }
        // Clips without sound play silence instead of breaking the mix.
        val sequence = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_VIDEO))
            .addItems(items)
            .build()
        val audioItems = audios.mapIndexed { index, audio ->
            audio.editedItem(declareDuration = true)
                // The sound of a video, when the audio was taken from one.
                .setRemoveVideo(true)
                .setEffects(
                    Effects(
                        listOf(
                            stereoMix(),
                            VolumeAudioProcessor(live = true, fade = audio.takeIf { it.hasFades }) {
                                gains.audio(index)
                            },
                        ),
                        emptyList(),
                    ),
                )
                .build()
        }
        clipStartsUs = starts
        // The scrubber's player cannot draw pictures on a surface: dragging
        // over a picture shows the composition instead.
        val videos = clips.indices.filterNot { clips[it].isImage }
        scrubIndices = IntArray(clips.size) { -1 }.also { indices ->
            videos.forEachIndexed { scrubIndex, clipIndex -> indices[clipIndex] = scrubIndex }
        }
        canScrub = videos.isNotEmpty()
        scrubber.setClips(videos.map { clips[it] })
        // The previous composition, and the surface it held, are replaced.
        if (producer == ScrubProducer.COMPOSITION) producer = ScrubProducer.NONE
        if (size != outputSize) {
            outputSize = size
            surface.setBufferSize(size.width, size.height)
        }
        val sequences = buildList {
            add(sequence)
            if (audioItems.isNotEmpty()) {
                add(EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO)).addItems(audioItems).build())
            }
        }
        val composition = Composition.Builder(sequences).build()
        this.composition = composition
        start(composition, globalMs(clipIndex, positionInClipUs))
        if (scrubbing) {
            // A trim drag plays the clip's whole range in the scrubber too.
            scrubTo(clipIndex, positionInClipUs)
        } else {
            emitGeometry(canvasGeometry(size))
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
        val positionMs = globalMs(clipIndex, positionInClipUs)
        slot?.exec {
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
            val (clipIndex, offsetUs) = locate(slot.positionMs * 1000)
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
            val positionMs = target?.let { globalMs(it.first, it.second) }
            val current = slot
            current?.exec {
                if (positionMs != null) player.seekTo(positionMs)
                attach(output, size)
                if (fromScrubber) awaitFirstFrame { emitGeometry(canvasGeometry(size)) }
                emitState()
            }
            if (fromScrubber) {
                // The composition may not draw a new frame when it stays on the
                // scrubber's last one: restore its shape anyway.
                main.postDelayed({
                    if (!scrubbing && slot === current && outputSize == size) emitGeometry(canvasGeometry(size))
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
                    awaitFirstFrame { emitGeometry(canvasGeometry(size)) }
                }
            }
            val positionMs = globalMs(clipIndex, positionInClipUs)
            slot.exec { player.seekTo(positionMs) }
        } else if (producer == ScrubProducer.COMPOSITION && showedPicture) {
            // Once a drag showed a picture the composition keeps the rest of
            // it: handed back to the scrubber, the paused composition is left
            // on the video's first frame when the drag ends.
            val positionMs = globalMs(clipIndex, positionInClipUs)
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
        slot = Slot(previous).apply {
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

    /** The composition's texture already has the canvas shape and orientation. */
    private fun canvasGeometry(size: Size) = VideoGeometry(
        width = size.width,
        height = size.height,
        rotationCorrectionDegrees = 0,
        pixelAspectRatio = 1f,
    )

    private fun emitGeometry(geometry: VideoGeometry) {
        if (released || geometry == lastGeometry) return
        lastGeometry = geometry
        listener.onVideoGeometry(geometry)
    }

    private fun globalMs(clipIndex: Int, positionInClipUs: Long): Long {
        val starts = clipStartsUs
        val index = clipIndex.coerceIn(0, starts.size - 2)
        val clipDurationUs = starts[index + 1] - starts[index]
        return (starts[index] + positionInClipUs.coerceIn(0, clipDurationUs)) / 1000
    }

    /** Clip under [globalUs]; a position on a cut belongs to the next clip. */
    private fun locate(globalUs: Long): Pair<Int, Long> {
        val starts = clipStartsUs
        val last = starts.size - 2
        for (i in 0 until last) {
            if (globalUs < starts[i + 1]) return i to (globalUs - starts[i]).coerceAtLeast(0)
        }
        return last to (globalUs - starts[last]).coerceIn(0, starts[last + 1] - starts[last])
    }

    /** One player and the thread it lives on. */
    /**
     * One [CompositionPlayer] on its own thread. It is built only once
     * [previous] has released its decoders, so quick edits in a row never
     * hold several sets of hardware decoders at once; a slot released before
     * that never builds its player.
     */
    private inner class Slot(previous: Slot?) : Player.Listener {
        private val thread = HandlerThread("KlipoPreview").apply { start() }
        private val handler = Handler(thread.looper)
        private var attachedSurface: Surface? = null
        private var released = false
        @Volatile
        private var releaseRequested = false
        private val releasedLatch = CountDownLatch(1)
        // Set on the playback thread, read on the frame thread.
        @Volatile
        private var onFirstFrame: (() -> Unit)? = null
        lateinit var player: CompositionPlayer
            private set

        /** Last known position, readable from the main thread. */
        @Volatile
        var positionMs = 0L
            private set

        private val positionTicker = object : Runnable {
            override fun run() {
                emitState()
                if (player.isPlaying) handler.postDelayed(this, POSITION_TICK_MS)
            }
        }

        init {
            handler.post {
                previous?.awaitReleased()
                if (releaseRequested) {
                    released = true
                    releasedLatch.countDown()
                    thread.quitSafely()
                    return@post
                }
                player = CompositionPlayer.Builder(context).setLooper(thread.looper).build()
                player.addListener(this)
                player.setVideoFrameMetadataListener { _, _, _, _ ->
                    val callback = onFirstFrame ?: return@setVideoFrameMetadataListener
                    onFirstFrame = null
                    main.post { if (slot === this) callback() }
                }
            }
        }

        /** Runs [block] on this player's thread, in call order. */
        fun exec(block: Slot.() -> Unit) {
            handler.post { if (!released) block() }
        }

        fun attach(output: Surface, size: Size) {
            if (output !== attachedSurface) {
                attachedSurface = output
                player.setVideoSurface(output, size)
            }
        }

        /** Runs [callback] on the main thread when the next frame is drawn. */
        fun awaitFirstFrame(callback: () -> Unit) {
            onFirstFrame = callback
        }

        /** Releases the surface before returning, so another player can take it. */
        fun detachNow() {
            val done = CountDownLatch(1)
            val posted = handler.post {
                // CompositionPlayer only clears the exact surface it holds.
                if (!released) attachedSurface?.let { player.clearVideoSurface(it) }
                attachedSurface = null
                done.countDown()
            }
            // A slot that never built its player has no thread left.
            if (posted) done.await(DETACH_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        }

        fun release() {
            releaseRequested = true
            handler.post {
                if (released) return@post
                released = true
                handler.removeCallbacks(positionTicker)
                player.removeListener(this)
                player.release()
                thread.quitSafely()
                releasedLatch.countDown()
            }
        }

        /** Waits, up to a limit, until this player has let go of its decoders. */
        fun awaitReleased() {
            releasedLatch.await(RELEASE_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        }

        fun emitState() {
            positionMs = player.currentPosition
            val (clipIndex, offsetUs) = locate(positionMs * 1000)
            val state = PlaybackState(
                isPlaying = player.isPlaying,
                clipIndex = clipIndex,
                positionInClipUs = offsetUs,
                ended = player.playbackState == Player.STATE_ENDED,
            )
            onMain { listener.onPlaybackState(state) }
        }

        /** Delivers [block] on the main thread while this is the live player. */
        private fun onMain(block: () -> Unit) {
            main.post { if (slot === this && !this@Media3Preview.released) block() }
        }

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

        override fun onPlayerError(error: PlaybackException) {
            val positionMs = player.currentPosition
            onMain { onError(error, positionMs) }
        }
    }

    private companion object {
        const val POSITION_TICK_MS = 33L
        const val RECOVERY_WINDOW_MS = 2000L
        const val DETACH_TIMEOUT_MS = 500L

        /** Longest wait for the previous player's release before building the next. */
        const val RELEASE_TIMEOUT_MS = 1000L

        /** Wait for the composition's frame after a drag before restoring its shape. */
        const val GEOMETRY_FALLBACK_MS = 300L


        /** Long side of the preview frame: sharp enough, light on the GPU. */
        const val PREVIEW_LONG_SIDE = 1280

        fun canvasSize(aspectRatio: Double): Size {
            val ratio = if (aspectRatio > 0) aspectRatio else 16.0 / 9
            fun even(value: Double) = (value / 2).roundToInt() * 2
            return if (ratio >= 1) {
                Size(PREVIEW_LONG_SIDE, even(PREVIEW_LONG_SIDE / ratio))
            } else {
                Size(even(PREVIEW_LONG_SIDE * ratio), PREVIEW_LONG_SIDE)
            }
        }
    }
}
