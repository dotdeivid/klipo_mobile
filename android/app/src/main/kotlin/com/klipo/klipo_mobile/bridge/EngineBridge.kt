package com.klipo.klipo_mobile.bridge

import android.content.Context
import android.util.Log
import com.klipo.klipo_mobile.engine.media3.LiveParamsMismatch
import com.klipo.klipo_mobile.engine.ExportQuality
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.export.ExportCoordinator
import com.klipo.klipo_mobile.export.ExportEvents
import com.klipo.klipo_mobile.export.ExportRequest
import com.klipo.klipo_mobile.export.TargetOutcome
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.MediaInspector
import com.klipo.klipo_mobile.engine.PreviewFactory
import com.klipo.klipo_mobile.engine.VideoGeometry
import com.klipo.klipo_mobile.engine.VideoPreview
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

private const val TAG = "EngineBridge"

/** Adapts the Pigeon [EngineApi] (preview player and export) to the engine roles it uses. Runs on the main thread. */
class EngineBridge(
    private val context: Context,
    private val inspector: MediaInspector,
    private val previews: PreviewFactory,
    private val coordinator: ExportCoordinator,
    private val textures: TextureRegistry,
    private val events: EngineEventsApi,
    /** Called before each export, e.g. to ask for the notification permission. */
    private val onExportStarting: () -> Unit = {},
) : EngineApi, ExportEvents {

    private val scope = MainScope()
    private var preview: VideoPreview? = null
    private var producer: TextureRegistry.SurfaceProducer? = null

    override suspend fun estimateBitrates(clips: List<ClipMessage>, pixelRatio: Double, frameRate: Long): List<Long> =
        mapErrors { inspector.estimateBitrates(clips.map { it.toEngineClip() }, pixelRatio, frameRate.toIntChecked("frameRate")) }
            .map { it.toLong() }

    override fun createPreview(): Long {
        disposePreview()
        val newProducer = textures.createSurfaceProducer()
        producer = newProducer
        preview = previews.createPreview(FlutterPreviewSurface(newProducer), previewListener)
        return newProducer.id()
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
            clipIndex.toIntChecked("clipIndex"),
            positionInClipUs,
            canvasAspectRatio,
        )
    }

    override fun play() = requirePreview().play()

    override fun pause() = requirePreview().pause()

    override fun seekTo(clipIndex: Long, positionInClipUs: Long) =
        requirePreview().seekTo(clipIndex.toIntChecked("clipIndex"), positionInClipUs)

    override fun setScrubbing(enabled: Boolean) = requirePreview().setScrubbing(enabled)

    override fun setLiveParams(clips: List<ClipLiveMessage>, audios: List<ClipLiveMessage>, muted: Boolean) {
        try {
            requirePreview().setLiveParams(clips.map { it.toLiveClip() }, audios.map { it.toLiveClip() }, muted)
        } catch (e: LiveParamsMismatch) {
            // Dart pushed for clips native does not hold (e.g. after a failed setClips). Failing would only surface
            // an error for a state the next setClips fixes, so the push is dropped.
            Log.w(TAG, "Ignoring live params that do not match the loaded clips", e)
        }
    }

    override fun startExport(
        clips: List<ClipMessage>,
        audios: List<ClipMessage>,
        overlays: List<OverlayMessage>,
        targets: List<ExportTargetMessage>,
    ) {
        // A second export is refused as busy below: the preview keeps playing then.
        if (!coordinator.store.state.value.running) preview?.releaseDecoders()
        onExportStarting()
        mapErrors {
            coordinator.start(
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

    override fun cancelExport() = coordinator.cancel()

    override fun exportStatus(): ExportStatusMessage? {
        val session = coordinator.store.state.value
        val request = session.request ?: return null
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
                    audioOnly = t.audioOnly,
                )
            },
            index = session.index.toLong(),
            percent = session.percent.toLong(),
            outcomes = session.outcomes.map { (index, outcome) -> outcome.toMessage(index) },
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

    override fun onBatchFinished(outcomes: Map<Int, TargetOutcome>) = send {
        events.onExportBatchFinished(outcomes.map { (index, outcome) -> outcome.toMessage(index) })
    }

    override fun disposePreview() {
        preview?.release()
        preview = null
        producer?.release()
        producer = null
    }

    fun dispose() {
        if (coordinator.events === this) coordinator.events = null
        disposePreview()
        // The engine is process-wide (EngineHolder, shared with ExportService): it is not ours to release.
        scope.cancel()
    }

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
