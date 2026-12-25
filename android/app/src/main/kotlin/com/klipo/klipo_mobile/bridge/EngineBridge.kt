package com.klipo.klipo_mobile.bridge

import android.content.Context
import java.io.File
import com.klipo.klipo_mobile.engine.CanvasAspect
import com.klipo.klipo_mobile.engine.ClipTransform
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.export.ExportCoordinator
import com.klipo.klipo_mobile.export.ExportEvents
import com.klipo.klipo_mobile.export.ExportRequest
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.VideoEngine
import com.klipo.klipo_mobile.engine.VideoGeometry
import com.klipo.klipo_mobile.engine.VideoPreview
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Adapts the Pigeon [EngineApi] to the [VideoEngine]. Runs on the main thread. */
class EngineBridge(
    private val context: Context,
    private val engine: VideoEngine,
    private val textures: TextureRegistry,
    private val events: EngineEventsApi,
    /** Called before each export, e.g. to ask for the notification permission. */
    private val onExportStarting: () -> Unit = {},
) : EngineApi, ExportEvents {

    private val scope = MainScope()
    private var preview: VideoPreview? = null
    private var producer: TextureRegistry.SurfaceProducer? = null
    private val thumbnailJobs = HashMap<Long, Deferred<ByteArray>>()
    private val earlyCancelledThumbnails = HashSet<Long>()
    private var lastStartedThumbnailId = -1L

    override suspend fun probe(uri: String): MediaInfoMessage {
        val info = try {
            engine.probe(uri)
        } catch (e: EngineException) {
            throw e.toApiError()
        }
        return MediaInfoMessage(
            uri = info.uri,
            durationUs = info.durationUs,
            width = info.width.toLong(),
            height = info.height.toLong(),
            rotationDegrees = info.rotationDegrees.toLong(),
            hasAudio = info.hasAudio,
            isImage = info.isImage,
        )
    }

    override suspend fun audioLevels(uri: String, stepUs: Long): ByteArray = try {
        engine.audioLevels(uri, stepUs)
    } catch (e: EngineException) {
        throw e.toApiError()
    }

    override fun createPreview(): Long {
        disposePreview()
        val newProducer = textures.createSurfaceProducer()
        producer = newProducer
        preview = engine.createPreview(FlutterPreviewSurface(newProducer), previewListener)
        return newProducer.id()
    }

    override suspend fun probeAudio(uri: String): AudioSourceMessage {
        val source = try {
            engine.probeAudio(uri)
        } catch (e: EngineException) {
            throw e.toApiError()
        }
        return AudioSourceMessage(uri = source.uri, name = source.name, durationUs = source.durationUs)
    }

    override fun setClips(
        clips: List<ClipMessage>,
        audios: List<ClipMessage>,
        clipIndex: Long,
        positionInClipUs: Long,
        canvasAspectRatio: Double,
    ) {
        requirePreview().setClips(
            clips.map { it.toEngineClip() },
            audios.map { it.toEngineClip() },
            clipIndex.toInt(),
            positionInClipUs,
            canvasAspectRatio,
        )
    }

    override fun play() = requirePreview().play()

    override fun pause() = requirePreview().pause()

    override fun seekTo(clipIndex: Long, positionInClipUs: Long) =
        requirePreview().seekTo(clipIndex.toInt(), positionInClipUs)

    override fun setScrubbing(enabled: Boolean) = requirePreview().setScrubbing(enabled)

    override fun setVolumes(volumes: List<Double>, audioVolumes: List<Double>, muted: Boolean) =
        requirePreview().setVolumes(volumes.map { it.toFloat() }, audioVolumes.map { it.toFloat() }, muted)

    override suspend fun thumbnail(
        requestId: Long,
        uri: String,
        timeUs: Long,
        minShortEdgePx: Long,
        exact: Boolean,
    ): ByteArray {
        // Requests start in id order, so an unknown id above the last started
        // one means its cancel arrived before the request coroutine ran.
        lastStartedThumbnailId = requestId
        if (earlyCancelledThumbnails.remove(requestId)) throw cancelledError(requestId)
        val job = scope.async { engine.thumbnail(uri, timeUs, minShortEdgePx.toInt(), exact) }
        thumbnailJobs[requestId] = job
        return try {
            job.await()
        } catch (_: CancellationException) {
            throw cancelledError(requestId)
        } catch (e: EngineException) {
            throw e.toApiError()
        } finally {
            thumbnailJobs.remove(requestId)
        }
    }

    override fun cancelThumbnail(requestId: Long) {
        val job = thumbnailJobs.remove(requestId)
        when {
            job != null -> job.cancel()
            requestId > lastStartedThumbnailId -> earlyCancelledThumbnails.add(requestId)
        }
    }

    override fun startExport(
        clips: List<ClipMessage>,
        audios: List<ClipMessage>,
        canvasAspectWidth: Long,
        canvasAspectHeight: Long,
    ) {
        preview?.releaseDecoders()
        onExportStarting()
        try {
            val canvas = if (canvasAspectWidth > 0 && canvasAspectHeight > 0) {
                CanvasAspect(canvasAspectWidth.toInt(), canvasAspectHeight.toInt())
            } else {
                null
            }
            ExportCoordinator.start(
                context,
                ExportRequest(clips.map { it.toEngineClip() }, audios.map { it.toEngineClip() }, canvas),
            )
        } catch (e: EngineException) {
            throw e.toApiError()
        }
    }

    override fun cancelExport() = ExportCoordinator.cancel()

    override fun onProgress(percent: Int) = send { events.onExportProgress(percent.toLong()) }

    override fun onCompleted(uri: String, warnings: List<ExportWarning>) = send {
        events.onExportCompleted(
            ExportResultMessage(
                uri = uri,
                warnings = warnings.map {
                    when (it) {
                        is ExportWarning.ResolutionReduced ->
                            ExportWarningMessage("resolution_reduced", it.outputHeight.toLong())
                        ExportWarning.HdrToSdr -> ExportWarningMessage("hdr_to_sdr")
                    }
                },
            ),
        )
    }

    override fun onFailed(error: EngineException) = send {
        events.onExportFailed(error.code.wireName, error.message ?: "")
    }

    override fun projectsDirectory(): String =
        File(context.filesDir, "projects").apply { mkdirs() }.absolutePath

    override fun disposePreview() {
        preview?.release()
        preview = null
        producer?.release()
        producer = null
    }

    fun dispose() {
        if (ExportCoordinator.events === this) ExportCoordinator.events = null
        disposePreview()
        scope.cancel()
        engine.release()
    }

    private fun cancelledError(requestId: Long) =
        EngineApiError("cancelled", "Thumbnail request $requestId was cancelled")

    private fun requirePreview(): VideoPreview =
        preview ?: throw EngineApiError("no_preview", "createPreview() was not called")

    private fun ClipMessage.toEngineClip() = EngineClip(
        sourceUri = sourceUri,
        sourceDurationUs = sourceDurationUs,
        startUs = startUs,
        endUs = endUs,
        volume = volume.toFloat(),
        transform = ClipTransform(
            scale = scale.toFloat(),
            rotationDegrees = rotationDegrees.toFloat(),
            offsetX = offsetX.toFloat(),
            offsetY = offsetY.toFloat(),
        ),
        isImage = isImage,
        fadeInUs = fadeInUs,
        fadeOutUs = fadeOutUs,
        speed = speed.toFloat(),
    )

    private val previewListener = object : PreviewListener {
        override fun onPlaybackState(state: PlaybackState) = send {
            events.onPlaybackState(
                PlaybackStateMessage(
                    isPlaying = state.isPlaying,
                    clipIndex = state.clipIndex.toLong(),
                    positionInClipUs = state.positionInClipUs,
                    ended = state.ended,
                ),
            )
        }

        override fun onVideoGeometry(geometry: VideoGeometry) = send {
            events.onVideoSize(
                VideoSizeMessage(
                    width = geometry.width.toLong(),
                    height = geometry.height.toLong(),
                    rotationCorrectionDegrees = geometry.rotationCorrectionDegrees.toLong(),
                    pixelAspectRatio = geometry.pixelAspectRatio.toDouble(),
                ),
            )
        }

        override fun onError(error: EngineException) = send {
            events.onError(error.code.wireName, error.message ?: "")
        }
    }

    private fun send(block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
            } catch (_: EngineApiError) {
                // Dart side not listening (e.g. during hot restart): drop the event.
            }
        }
    }
}

internal fun EngineException.toApiError() = EngineApiError(code.wireName, message)
