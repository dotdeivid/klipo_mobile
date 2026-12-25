package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import android.graphics.Matrix
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.TransformationRequest
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.klipo.klipo_mobile.engine.CanvasAspect
import com.klipo.klipo_mobile.engine.ClipTransform
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.engine.isOutOfSpace

/**
 * Writes the clips with Transformer, choosing the lightest way that keeps the
 * cuts exact:
 * - one untouched clip: copy the streams (no re-encoding);
 * - one trimmed clip from an MP4: copy and trim with an MP4 edit list;
 * - anything else (also when audios are mixed in): re-encode once, on hardware, at no less than the source
 *   bitrate, in H.265 when the source is H.265.
 * When a lighter way fails, the next one is tried. HDR is kept when the
 * device can, otherwise Transformer converts it to SDR.
 */
@OptIn(UnstableApi::class)
internal class Media3ExportJob(
    private val context: Context,
    private val clips: List<EngineClip>,
    private val audios: List<EngineClip>,
    private val canvas: CanvasAspect?,
    /** Wanted short side of the output in pixels; null keeps the native size. Never upscales. */
    private val targetShortSide: Int?,
    private val overlays: List<BitmapOverlay>,
    private val sources: Map<String, SourceFormat>,
    private val outputPath: String,
    private val listener: ExportListener,
) : ExportJob, Transformer.Listener {

    private enum class Mode { COPY, EDIT_LIST_TRIM, REENCODE }

    private val handler = Handler(Looper.getMainLooper())
    // Lazy: chooseModes reads canvasPresentation, declared further down.
    private val modes by lazy { chooseModes() }
    private var modeIndex = 0
    private var transformer: Transformer? = null
    private val warnings = linkedSetOf<ExportWarning>()
    private val progress = ProgressHolder()
    private var finished = false

    private val progressPoller = object : Runnable {
        override fun run() {
            val current = transformer ?: return
            if (current.getProgress(progress) == Transformer.PROGRESS_STATE_AVAILABLE) {
                listener.onProgress(progress.progress)
            }
            handler.postDelayed(this, PROGRESS_INTERVAL_MS)
        }
    }

    fun start() {
        startMode()
        handler.post(progressPoller)
    }

    override fun cancel() {
        if (finished) return
        finished = true
        handler.removeCallbacksAndMessages(null)
        transformer?.cancel()
        transformer = null
        releaseOverlays()
    }

    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
        finish { listener.onCompleted(warnings.toList()) }
    }

    override fun onError(
        composition: Composition,
        exportResult: ExportResult,
        exportException: ExportException,
    ) {
        Log.w(TAG, "Export failed (${modes[modeIndex]})", exportException)
        if (!finished && canRetry(exportException)) {
            // Start the next way outside Transformer's callback.
            handler.post { nextModeOrFail(exportException) }
        } else {
            finish { listener.onFailed(exportException.toEngineException()) }
        }
    }

    override fun onFallbackApplied(
        composition: Composition,
        originalTransformationRequest: TransformationRequest,
        fallbackTransformationRequest: TransformationRequest,
    ) {
        if (fallbackTransformationRequest.outputHeight != originalTransformationRequest.outputHeight) {
            warnings += ExportWarning.ResolutionReduced(fallbackTransformationRequest.outputHeight)
        }
        if (fallbackTransformationRequest.hdrMode != originalTransformationRequest.hdrMode) {
            warnings += ExportWarning.HdrToSdr
        }
    }

    private fun chooseModes(): List<Mode> {
        // Composing on a canvas always draws new frames.
        // Mixing audios in produces a new soundtrack.
        // Overlays are drawn on every frame.
        if (canvasPresentation != null || audios.isNotEmpty() || overlays.isNotEmpty()) return listOf(Mode.REENCODE)
        val clip = clips.singleOrNull()?.takeUnless { it.isImage || it.hasFades || it.speed != 1f || it.curve.hasRamps } ?: return listOf(Mode.REENCODE)
        val source = sources.getValue(clip.sourceUri)
        return when {
            // A copy keeps the original sound, so the volume must be unchanged.
            clip.startUs == 0L && clip.endUs >= source.durationUs && clip.volume == 1f ->
                listOf(Mode.COPY, Mode.REENCODE)
            // An edit list keeps the trimmed media in the file; processed
            // sound would not line up with it.
            source.isMp4 && clip.volume == 1f -> listOf(Mode.EDIT_LIST_TRIM, Mode.REENCODE)
            else -> listOf(Mode.REENCODE)
        }
    }

    private fun startMode() {
        if (finished) return
        val mode = modes[modeIndex]
        val newTransformer = buildTransformer(mode)
        transformer = newTransformer
        try {
            newTransformer.start(buildComposition(mode), outputPath)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Export could not start (${modes[modeIndex]})", e)
            // Invalid configuration for this way (e.g. edit list not applicable).
            nextModeOrFail(e)
        }
    }

    private fun nextModeOrFail(cause: Exception) {
        if (finished) return
        if (modeIndex < modes.lastIndex) {
            modeIndex++
            startMode()
        } else {
            val error = (cause as? ExportException)?.toEngineException()
                ?: EngineException(EngineErrorCode.EXPORT_FAILED, cause.message ?: "Export failed", cause)
            finish { listener.onFailed(error) }
        }
    }

    private fun canRetry(exception: ExportException): Boolean =
        modeIndex < modes.lastIndex &&
            exception.errorCode !in NON_RETRIABLE_ERRORS &&
            !exception.isOutOfSpace()

    private fun buildTransformer(mode: Mode): Transformer {
        val builder = Transformer.Builder(context)
            .setLooper(Looper.getMainLooper())
            .addListener(this)
        when (mode) {
            Mode.COPY -> Unit
            Mode.EDIT_LIST_TRIM -> builder.experimentalSetMp4EditListTrimEnabled(true)
            Mode.REENCODE -> {
                // Pictures have no bitrate of their own; videos set it.
                val source = mainSources.maxBy { it.videoBitrate }
                val bitrate = maxOf((source.videoBitrate * pixelRatio).toInt(), MIN_BITRATE)
                builder
                    .setVideoMimeType(targetVideoMimeType())
                    .setEncoderFactory(
                        DefaultEncoderFactory.Builder(context)
                            .setRequestedVideoEncoderSettings(
                                VideoEncoderSettings.Builder().setBitrate(bitrate).build(),
                            )
                            // Picks the closest supported resolution; reported
                            // through onFallbackApplied.
                            .setEnableFallback(true)
                            .build(),
                    )
            }
        }
        return builder.build()
    }

    /** H.265 when any source is H.265 (or Dolby Vision on top of it). */
    private fun targetVideoMimeType(): String {
        val hevc = sources.values.any {
            it.videoMimeType == MimeTypes.VIDEO_H265 || it.videoMimeType == MimeTypes.VIDEO_DOLBY_VISION
        }
        return if (hevc) MimeTypes.VIDEO_H265 else MimeTypes.VIDEO_H264
    }

    private fun buildComposition(mode: Mode): Composition {
        val starts = timelineStarts(clips)
        val items = clips.mapIndexed { index, clip ->
            val edited = if (mode == Mode.COPY) {
                EditedMediaItem.Builder(MediaItem.fromUri(clip.sourceUri))
            } else {
                clip.editedItem(declareDuration = false)
            }
            val videoEffects = listOfNotNull(
                canvasPresentation,
                placement(clip.transform),
                clip.fadeEffect(starts[index]),
            )
            // Re-encoding mixes the sound, in stereo.
            val audioEffects = if (mode == Mode.REENCODE) {
                listOf(stereoMix()) + clip.audioEffects()
            } else {
                clip.audioEffects()
            }
            if (videoEffects.isNotEmpty() || audioEffects.isNotEmpty()) {
                edited.setEffects(Effects(audioEffects, videoEffects))
            }
            edited.build()
        }
        // With audio in the sequence, Transformer fills videos that have none
        // with silence, so videos with and without sound can be joined.
        val trackTypes = if (sources.values.any { it.hasAudio }) {
            setOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_VIDEO)
        } else {
            setOf(C.TRACK_TYPE_VIDEO)
        }
        val sequences = buildList {
            add(EditedMediaItemSequence.Builder(trackTypes).addItems(items).build())
            if (audios.isNotEmpty()) {
                add(
                    buildAudioSequence(audios, declareDuration = false) { _, audio ->
                        listOf(stereoMix()) + audio.audioEffects()
                    },
                )
            }
        }
        return Composition.Builder(sequences)
            // Overlays are SDR bitmaps: drawing them over HDR frames distorts
            // the colors, so with overlays HDR sources are tone-mapped to SDR.
            .setHdrMode(
                if (overlays.isEmpty()) {
                    Composition.HDR_MODE_KEEP_HDR
                } else {
                    Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL
                },
            )
            .apply {
                // Composition effects run on the composed canvas frame, after
                // every clip is fitted and placed, so overlays use canvas
                // coordinates. Without overlays nothing is added.
                // The master limiter only matters when audios are summed in.
                val audioEffects = if (audios.isNotEmpty()) listOf<AudioProcessor>(MasterLimiter()) else emptyList()
                // One effect per overlay: a single OverlayEffect with several
                // bitmaps mixed up their textures on the device.
                val videoEffects = overlays.map { OverlayEffect(listOf(it)) }
                if (audioEffects.isNotEmpty() || videoEffects.isNotEmpty()) {
                    setEffects(Effects(audioEffects, videoEffects))
                }
            }
            .build()
    }

    /**
     * Fits each video, centered, in the output frame; black fills the rest.
     * Without a canvas the frame is the first video's, which only needs
     * drawing when the other videos have a different size.
     */
    private val canvasPresentation: Presentation? by lazy {
        val (width, height) = outputSize ?: return@lazy null
        Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT)
    }

    /** Sources that set the output's size and bitrate: the videos, or the pictures when there are only pictures. */
    private val mainSources: List<SourceFormat> by lazy {
        val used = clips.map { sources.getValue(it.sourceUri) }
        used.filterNot { it.isImage }.ifEmpty { used }
    }

    /**
     * Size of the composed frame, or null when the video is written as is. A
     * [targetShortSide] below the native short side forces a frame of that
     * size; otherwise this is the native size.
     */
    private val outputSize: Pair<Int, Int>? by lazy {
        val native = nativeOutputSize
        val target = targetShortSide ?: return@lazy native
        val (width, height) = native ?: mainSources.first().let { it.displayWidth to it.displayHeight }
        val shortSide = minOf(width, height)
        if (target >= shortSide) return@lazy native
        val factor = target.toDouble() / shortSide
        evenPixels(width * factor) to evenPixels(height * factor)
    }

    /** Output pixels over native pixels: scales the bitrate of a reduced export. */
    private val pixelRatio: Double by lazy {
        val native = nativeOutputSize ?: mainSources.first().let { it.displayWidth to it.displayHeight }
        val scaled = outputSize ?: return@lazy 1.0
        (scaled.first.toDouble() * scaled.second / (native.first.toDouble() * native.second)).coerceAtMost(1.0)
    }

    private val nativeOutputSize: Pair<Int, Int>? by lazy {
        // Pictures are drawn at their reduced size, never their full resolution.
        val needsFrame = canvas != null ||
            clips.any { !it.transform.isIdentity || it.isImage } ||
            sources.values.map { it.displayWidth to it.displayHeight }.distinct().size > 1
        when {
            !needsFrame -> null
            canvas != null -> canvasSize(canvas)
            else -> {
                val largest = mainSources.maxBy { it.displayWidth.toLong() * it.displayHeight }
                largest.displayWidth to largest.displayHeight
            }
        }
    }

    /**
     * Moves the fitted frame like the preview does: scale and rotate around
     * the center, then offset. The matrix works in normalized coordinates
     * (-1..1 on both axes, y up), so rotation is done in square units
     * (scaling x by the aspect ratio) to avoid skewing the picture, and is
     * negated because clockwise on screen is negative with y up.
     */
    private fun placement(transform: ClipTransform): MatrixTransformation? {
        if (transform.isIdentity) return null
        val (width, height) = outputSize ?: return null
        val aspect = width.toFloat() / height
        val matrix = Matrix().apply {
            postScale(transform.scale, transform.scale)
            postScale(aspect, 1f)
            postRotate(-transform.rotationDegrees)
            postScale(1f / aspect, 1f)
            postTranslate(2 * transform.offsetX, -2 * transform.offsetY)
        }
        return MatrixTransformation { matrix }
    }

    /**
     * Output size of the canvas: its short side matches the largest short
     * side among the videos, so none loses resolution (a 1080p video on 9:16
     * gives 1080x1920).
     */
    private fun canvasSize(aspect: CanvasAspect): Pair<Int, Int> {
        val shortSide = mainSources.maxOf { minOf(it.displayWidth, it.displayHeight) }
        return if (aspect.width >= aspect.height) {
            evenPixels(shortSide * aspect.width.toDouble() / aspect.height) to evenPixels(shortSide.toDouble())
        } else {
            evenPixels(shortSide.toDouble()) to evenPixels(shortSide * aspect.height.toDouble() / aspect.width)
        }
    }

    /** Lets go of the overlay bitmaps; each is recycled once the GL side has too. */
    private fun releaseOverlays() {
        overlays.forEach { (it as? TimedBitmapOverlay)?.finish() }
    }

    private inline fun finish(report: () -> Unit) {
        if (finished) return
        finished = true
        handler.removeCallbacksAndMessages(null)
        transformer = null
        releaseOverlays()
        report()
    }

    private fun ExportException.toEngineException(): EngineException {
        val code = when {
            errorCode == ExportException.ERROR_CODE_IO_NO_PERMISSION ||
                errorCode == ExportException.ERROR_CODE_IO_FILE_NOT_FOUND -> EngineErrorCode.PERMISSION_LOST
            errorCode == ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED ||
                errorCode == ExportException.ERROR_CODE_ENCODING_FORMAT_UNSUPPORTED -> EngineErrorCode.UNSUPPORTED_FILE
            isOutOfSpace() -> EngineErrorCode.NO_SPACE
            else -> EngineErrorCode.EXPORT_FAILED
        }
        return EngineException(code, message ?: errorCodeName, this)
    }

    private companion object {
        const val TAG = "Media3ExportJob"
        const val PROGRESS_INTERVAL_MS = 250L
        const val MIN_BITRATE = 1_000_000

        /** Failures that another way of writing would not fix. */
        val NON_RETRIABLE_ERRORS = setOf(
            ExportException.ERROR_CODE_IO_NO_PERMISSION,
            ExportException.ERROR_CODE_IO_FILE_NOT_FOUND,
        )
    }
}
