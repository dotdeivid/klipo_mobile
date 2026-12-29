package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.FrameStore
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.MediaInfo
import com.klipo.klipo_mobile.engine.ExportOptions
import com.klipo.klipo_mobile.engine.OutputFrame
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.PreviewSurface
import com.klipo.klipo_mobile.engine.VideoEngine
import com.klipo.klipo_mobile.engine.VideoPreview
import com.klipo.klipo_mobile.engine.thumbnails.ThumbnailCache
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** [VideoEngine] backed by Jetpack Media3. */
class Media3VideoEngine(context: Context) : VideoEngine {
    private val appContext = context.applicationContext
    private val backgroundScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    // Few parallel extractions: decoders are a scarce hardware resource.
    private val thumbnailDispatcher = Dispatchers.IO.limitedParallelism(2)

    // Waveforms decode whole audio tracks: on their own worker they never
    // hold up the thumbnails.
    private val levelsDispatcher = Dispatchers.IO.limitedParallelism(1)
    private val frameGrabber = FrameGrabber(appContext, backgroundScope)
    private val thumbnailCache = ThumbnailCache(File(appContext.cacheDir, "thumbnails"))
    private val audioLevels = AudioLevels(appContext, File(appContext.cacheDir, "levels"))

    private val frameStore = FrameStore(File(appContext.filesDir, "frames"))

    // Directories features registered; their files are cleaned like freeze frames.
    private val privateStores = ConcurrentHashMap<String, FrameStore>()

    init {
        backgroundScope.launch { thumbnailCache.trimDisk() }
    }

    override suspend fun probe(uri: String): MediaInfo =
        withContext(Dispatchers.IO) { MediaProber.probe(appContext, uri) }

    override suspend fun estimateBitrates(clips: List<EngineClip>, pixelRatio: Double, frameRate: Int): List<Int> =
        withContext(Dispatchers.IO) {
            ExportEncoding.estimate(
                clips.map {
                    val source = SourceFormat.read(appContext, it.sourceUri)
                    ExportEncoding.Source(source.videoBitrate, source.frameRate, source.isImage)
                },
                pixelRatio,
                frameRate,
            )
        }

    override suspend fun probeAudio(uri: String): AudioSource =
        withContext(Dispatchers.IO) { MediaProber.probeAudio(appContext, uri) }

    override suspend fun audioLevels(uri: String, stepUs: Long): ByteArray =
        withContext(levelsDispatcher) { audioLevels.read(uri, stepUs) }

    override fun createPreview(surface: PreviewSurface, listener: PreviewListener): VideoPreview =
        Media3Preview(appContext, surface, listener)

    override suspend fun thumbnail(
        uri: String,
        timeUs: Long,
        minShortEdgePx: Int,
        exact: Boolean,
    ): ByteArray {
        // "|png" keeps these apart from older JPEG entries, which lost the alpha of pictures.
        val key = "$uri|$timeUs|$minShortEdgePx|$exact|png"
        // Cached frames do not wait behind frames being decoded.
        withContext(Dispatchers.IO) { thumbnailCache.get(key) }?.let { return it }
        return withContext(thumbnailDispatcher) { extractThumbnail(key, uri, timeUs, minShortEdgePx, exact) }
    }

    private suspend fun extractThumbnail(
        key: String,
        uri: String,
        timeUs: Long,
        minShortEdgePx: Int,
        exact: Boolean,
    ): ByteArray = withContext(thumbnailDispatcher) {
        thumbnailCache.get(key)?.let { return@withContext it }
        val bitmap = frameGrabber.grab(uri, timeUs, minShortEdgePx, exact)
        try {
            ensureActive()
            val bytes = ByteArrayOutputStream().use { out ->
                // Pictures with transparency (image overlays) stay lossless so the alpha survives.
                if (bitmap.hasAlpha()) {
                    bitmap.compress(Bitmap.CompressFormat.PNG, PNG_QUALITY, out)
                } else {
                    bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
                }
                out.toByteArray()
            }
            thumbnailCache.put(key, bytes)
            bytes
        } finally {
            bitmap.recycle()
        }
    }

    override suspend fun extractFrame(uri: String, timeUs: Long): String = withContext(thumbnailDispatcher) {
        val bitmap = frameGrabber.grabFull(uri, timeUs)
        try {
            ensureActive()
            frameStore.save(bitmap)
        } finally {
            bitmap.recycle()
        }
    }

    override suspend fun deleteUnusedFrames(usedUris: List<String>) {
        withContext(Dispatchers.IO) {
            val nowMs = System.currentTimeMillis()
            frameStore.deleteUnused(usedUris, nowMs)
            privateStores.values.forEach { it.deleteUnused(usedUris, nowMs) }
        }
    }

    override fun registerPrivateDirectory(directory: File) {
        privateStores.putIfAbsent(directory.absolutePath, FrameStore(directory))
    }

    override suspend fun startExport(
        clips: List<EngineClip>,
        audios: List<EngineClip>,
        frame: OutputFrame?,
        options: ExportOptions,
        overlays: List<EngineOverlay>,
        outputPath: String,
        listener: ExportListener,
    ): ExportJob {
        val sources = withContext(Dispatchers.IO) {
            clips.map { it.sourceUri }.distinct().associateWith { SourceFormat.read(appContext, it) }
        }
        val overlayEffects = withContext(Dispatchers.IO) { preparedOverlaysFor(overlays).newOverlays() }
        return Media3ExportJob(appContext, clips, audios, frame, options, overlayEffects, sources, outputPath, listener).also { it.start() }
    }

    /** The overlays of the running batch, decoded once; keyed by the list the batch's targets share. */
    private var batchOverlays: Pair<List<EngineOverlay>, PreparedOverlays>? = null

    @Synchronized
    private fun preparedOverlaysFor(overlays: List<EngineOverlay>): PreparedOverlays {
        batchOverlays?.let { if (it.first === overlays) return it.second }
        batchOverlays?.second?.close()
        return ExportOverlays.prepare(appContext, overlays).also { batchOverlays = overlays to it }
    }

    @Synchronized
    override fun endExportBatch() {
        batchOverlays?.second?.close()
        batchOverlays = null
    }

    override fun trimMemory() {
        // Idle extractors and retrievers close once their running extraction ends.
        frameGrabber.release()
        thumbnailCache.clearMemory()
        MediaProber.clearCaches()
        SourceFormat.clearCache()
        FilterLuts.clear()
    }

    override fun release() {
        // backgroundScope stays alive: it runs the pending retriever releases.
        frameGrabber.release()
    }

    private companion object {
        const val JPEG_QUALITY = 75
        const val PNG_QUALITY = 100
    }
}
