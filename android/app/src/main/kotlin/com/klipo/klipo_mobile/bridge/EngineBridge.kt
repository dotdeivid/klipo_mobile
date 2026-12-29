package com.klipo.klipo_mobile.bridge

import android.content.Context
import java.io.File
import com.klipo.klipo_mobile.engine.ExportQuality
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
        return mapErrors { engine.probe(uri) }.toMessage()
    }

    override suspend fun estimateBitrates(clips: List<ClipMessage>, pixelRatio: Double, frameRate: Long): List<Long> =
        mapErrors { engine.estimateBitrates(clips.map { it.toEngineClip() }, pixelRatio, frameRate.toInt()) }
            .map { it.toLong() }

    override suspend fun audioLevels(uri: String, stepUs: Long): ByteArray =
        mapErrors { engine.audioLevels(uri, stepUs) }

    override fun createPreview(): Long {
        disposePreview()
        val newProducer = textures.createSurfaceProducer()
        producer = newProducer
        preview = engine.createPreview(FlutterPreviewSurface(newProducer), previewListener)
        return newProducer.id()
    }

    override suspend fun probeAudio(uri: String): AudioSourceMessage {
        return mapErrors { engine.probeAudio(uri) }.toMessage()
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

    override fun setFilters(lutAssets: List<String?>) = requirePreview().setFilters(lutAssets)

    override fun setAdjusts(adjusts: List<AdjustMessage>) =
        requirePreview().setAdjusts(adjusts.map { it.toColorAdjust() })

    override fun setFades(fadeInsUs: List<Long>, fadeOutsUs: List<Long>) =
        requirePreview().setFades(fadeInsUs, fadeOutsUs)

    override fun setTransitionSpans(
        zoomInsUs: List<Long>,
        zoomOutsUs: List<Long>,
        blurInsUs: List<Long>,
        blurOutsUs: List<Long>,
    ) = requirePreview().setTransitionSpans(zoomInsUs, zoomOutsUs, blurInsUs, blurOutsUs)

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
        overlays: List<OverlayMessage>,
        targets: List<ExportTargetMessage>,
    ) {
        preview?.releaseDecoders()
        onExportStarting()
        mapErrors {
            ExportCoordinator.start(
                context,
                ExportRequest(
                    clips.map { it.toEngineClip() },
                    audios.map { it.toEngineClip() },
                    overlays.map { it.toEngineOverlay() },
                    targets.map { it.toExportTarget() },
                ),
            )
        }
    }

    override fun cancelExport() = ExportCoordinator.cancel()

    override fun exportStatus(): ExportStatusMessage? {
        val request = ExportCoordinator.activeRequest() ?: return null
        return ExportStatusMessage(
            targets = request.targets.map { t ->
                ExportTargetMessage(
                    targetShortSide = t.targetShortSide?.toLong() ?: 0L,
                    fileName = t.fileName ?: "",
                    outputWidth = t.frame?.width?.toLong() ?: 0L,
                    outputHeight = t.frame?.height?.toLong() ?: 0L,
                    pixelRatio = t.frame?.pixelRatio ?: 1.0,
                    frameRate = t.options.frameRate.toLong(),
                    quality = when (t.options.quality) {
                        ExportQuality.LOW -> ExportQualityMessage.LOW
                        ExportQuality.RECOMMENDED -> ExportQualityMessage.RECOMMENDED
                        ExportQuality.HIGH -> ExportQualityMessage.HIGH
                    },
                )
            },
            index = ExportCoordinator.currentIndex.toLong(),
            percent = ExportCoordinator.currentPercent.toLong(),
        )
    }

    override fun onProgress(percent: Int) = send { events.onExportProgress(percent.toLong()) }

    override fun onCompleted(uri: String, warnings: List<ExportWarning>) = send {
        events.onExportCompleted(
            ExportResultMessage(uri = uri, warnings = warnings.map { it.toMessage() }),
        )
    }

    override fun onFailed(error: EngineException) = send {
        events.onExportFailed(error.code.wireName, error.message ?: "")
    }

    override suspend fun extractFrame(uri: String, sourceUs: Long): String =
        mapErrors { engine.extractFrame(uri, sourceUs) }

    override suspend fun deleteUnusedFrames(usedUris: List<String>) = engine.deleteUnusedFrames(usedUris)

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
        // The engine is process-wide (EngineHolder, shared with ExportService): it is not ours to release.
        scope.cancel()
    }

    private fun cancelledError(requestId: Long) =
        EngineApiError("cancelled", "Thumbnail request $requestId was cancelled")

    private fun requirePreview(): VideoPreview =
        preview ?: throw EngineApiError("no_preview", "createPreview() was not called")

    private val previewListener = object : PreviewListener {
        override fun onPlaybackState(state: PlaybackState) = send {
            events.onPlaybackState(state.toMessage())
        }

        override fun onVideoGeometry(geometry: VideoGeometry) = send {
            events.onVideoSize(geometry.toMessage())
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

/** Runs [block], reporting an [EngineException] to Dart as an [EngineApiError]. */
private inline fun <T> mapErrors(block: () -> T): T =
    try {
        block()
    } catch (e: EngineException) {
        throw e.toApiError()
    }
