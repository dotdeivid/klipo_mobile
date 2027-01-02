package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.inspector.frame.FrameExtractor
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.coroutines.coroutineContext
import kotlin.math.ceil

/**
 * Extracts small video frames, or the picture itself for a photo. Keeps one retriever per source (they are slow
 * to open and not thread-safe) and evicts the least recently used ones.
 *
 * Frames come from Media3's [FrameExtractor] first: it decodes through the same codecs as the preview, so 4K, HDR
 * and long-GOP sources that the platform retriever fails on or returns blank for still get a picture. If it cannot
 * decode a source at all (unsupported format), that source falls back to the retriever for good; after other
 * failures it does so for a while (see [ExtractorHealth]) and is tried again.
 */
@OptIn(UnstableApi::class)
internal class FrameGrabber(
    private val context: Context,
    private val releaseScope: CoroutineScope,
) {
    private class Source {
        val lock = Mutex()
        // Seek parameters are fixed per extractor: one for exact frames, one for the nearest sync frame.
        val extractors = arrayOfNulls<FrameExtractor>(2)
        // The short edge each extractor scales to: another size needs another extractor.
        val extractorEdges = IntArray(2)
        val health = ExtractorHealth()

        // Opened only when the extractor cannot serve a frame: opening reads the file. Under [lock].
        var retriever: MediaMetadataRetriever? = null
        var longToShortRatio = 1.0

        fun closeExtractors() {
            extractors.forEachIndexed { index, extractor ->
                extractor?.close()
                extractors[index] = null
            }
        }

        /** Released (evicted or trimmed): whatever a late grab opens on it is closed right after. Under [lock]. */
        var closed = false

        fun releaseAll() {
            closed = true
            closeExtractors()
            retriever?.release()
            retriever = null
        }
    }

    private val sources = object : LinkedHashMap<String, Source>(MAX_SOURCES, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Source>): Boolean {
            if (size <= MAX_SOURCES) return false
            releaseLater(eldest.value)
            return true
        }
    }

    /** Must be called off the main thread. */
    suspend fun grab(uri: String, timeUs: Long, minShortEdgePx: Int, exact: Boolean): Bitmap {
        if (Pictures.isImage(context, uri)) return Pictures.decode(context, uri, minShortEdgePx * PICTURE_BOX)
        val source = sourceFor(uri)
        return source.lock.withLock {
            try {
                grabLocked(uri, source, timeUs, minShortEdgePx, exact)
            } finally {
                if (source.closed) source.releaseAll()
            }
        }
    }

    /** [grab] with the lock of [source] held. */
    private suspend fun grabLocked(uri: String, source: Source, timeUs: Long, minShortEdgePx: Int, exact: Boolean): Bitmap {
        return run {
            coroutineContext.ensureActive()
            extract(uri, source, timeUs, minShortEdgePx, exact)?.let { return it }
            val retriever = retrieverOf(uri, source)
            // The frame is scaled to fit a square box: its short edge becomes
            // box / ratio, whatever the orientation.
            val box = ceil(minShortEdgePx * source.longToShortRatio).toInt()
            val option = if (exact) {
                MediaMetadataRetriever.OPTION_CLOSEST
            } else {
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            }
            retriever.getScaledFrameAtTime(timeUs, option, box, box)
                ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No frame at $timeUs us in $uri")
        }
    }

    /**
     * The exact frame at [timeUs] at the source's own resolution, upright. Must be called off the main thread.
     * Uses a one-off extractor: the cached ones scale their frames down.
     */
    suspend fun grabFull(uri: String, timeUs: Long): Bitmap {
        if (Pictures.isImage(context, uri)) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Not a video: $uri")
        val source = sourceFor(uri)
        return source.lock.withLock {
            try {
                coroutineContext.ensureActive()
                extractFull(uri, timeUs)
                    ?: retrieverOf(uri, source).getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No frame at $timeUs us in $uri")
            } finally {
                if (source.closed) source.releaseAll()
            }
        }
    }

    /** Media3's frame at full size, or null when it cannot decode this source (the caller falls back). */
    private suspend fun extractFull(uri: String, timeUs: Long): Bitmap? {
        val extractor = try {
            FrameExtractor.Builder(context, MediaItem.fromUri(uri))
                .setSeekParameters(SeekParameters.EXACT)
                .build()
        } catch (e: Exception) {
            Log.w(TAG, "Cannot build a full-size frame extractor for $uri", e)
            return null
        }
        return try {
            extractor.getFrame(timeUs / 1000).await().bitmap
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "Full-size frame at $timeUs us of $uri failed; falling back to the retriever", e)
            null
        } finally {
            extractor.close()
        }
    }

    /** The frame from Media3's extractor, or null once it failed for this source (the caller falls back). */
    private suspend fun extract(uri: String, source: Source, timeUs: Long, minShortEdgePx: Int, exact: Boolean): Bitmap? {
        if (source.health.blocked(SystemClock.elapsedRealtime())) return null
        return try {
            val slot = if (exact) 1 else 0
            // The extractor scales to a fixed short edge: a smaller one is replaced, a bigger one is kept (the
            // edge is a minimum), so screens asking for different sizes do not rebuild the hardware decoder.
            if (source.extractorEdges[slot] < minShortEdgePx) {
                source.extractors[slot]?.close()
                source.extractors[slot] = null
            }
            val extractor = source.extractors[slot] ?: FrameExtractor.Builder(context, MediaItem.fromUri(uri))
                .setEffects(listOf(Presentation.createForShortSide(minShortEdgePx)))
                .setSeekParameters(if (exact) SeekParameters.EXACT else SeekParameters.CLOSEST_SYNC)
                .build()
                .also {
                    source.extractors[slot] = it
                    source.extractorEdges[slot] = minShortEdgePx
                }
            extractor.getFrame(timeUs / 1000).await().bitmap.also { source.health.onSuccess() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val definitive = isDefinitiveExtractorFailure(e.playbackErrorCode())
            Log.w(TAG, "Frame extractor failed for $uri (${if (definitive) "unsupported source" else "may retry"})", e)
            source.health.onFailure(definitive, SystemClock.elapsedRealtime())
            source.closeExtractors()
            null
        }
    }

    fun release() {
        synchronized(sources) {
            sources.values.forEach(::releaseLater)
            sources.clear()
        }
    }

    private fun sourceFor(uri: String): Source = synchronized(sources) { sources.getOrPut(uri) { Source() } }

    /** The retriever of [source], opened on first use. Call with its lock held. */
    private fun retrieverOf(uri: String, source: Source): MediaMetadataRetriever {
        source.retriever?.let { return it }
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, Uri.parse(uri))
        } catch (e: SecurityException) {
            retriever.release()
            throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
        } catch (e: Exception) {
            retriever.release()
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
        }
        val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
        val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
        source.longToShortRatio = if (width > 0 && height > 0) {
            maxOf(width, height).toDouble() / minOf(width, height)
        } else {
            1.0
        }
        source.retriever = retriever
        return retriever
    }

    /** Releases after any running extraction on that source finishes. */
    private fun releaseLater(source: Source) {
        releaseScope.launch { source.lock.withLock { source.releaseAll() } }
    }

    private companion object {
        const val TAG = "FrameGrabber"
        const val MAX_SOURCES = 4

        /** Long side, in short edges, a picture is decoded at: covers panoramas. */
        const val PICTURE_BOX = 3
    }
}

private suspend fun <T> ListenableFuture<T>.await(): T = suspendCancellableCoroutine { continuation ->
    Futures.addCallback(
        this,
        object : FutureCallback<T> {
            override fun onSuccess(result: T) = continuation.resumeWith(Result.success(result))
            override fun onFailure(t: Throwable) = continuation.resumeWith(Result.failure(t))
        },
        MoreExecutors.directExecutor(),
    )
    continuation.invokeOnCancellation { cancel(true) }
}

/**
 * Whether Media3's frame extractor can be used for a source. A source it definitely cannot decode (unsupported
 * format or container) is blocked for good; other failures (a busy or momentarily failing codec) block it only
 * after [MAX_FAILURES] in a row, and only for [RETRY_WINDOW_MS].
 */
internal class ExtractorHealth {
    private var failures = 0
    private var blockedUntilMs = 0L

    fun blocked(nowMs: Long) = nowMs < blockedUntilMs

    fun onSuccess() {
        failures = 0
    }

    fun onFailure(definitive: Boolean, nowMs: Long) {
        if (definitive) {
            blockedUntilMs = Long.MAX_VALUE
        } else if (++failures >= MAX_FAILURES) {
            failures = 0
            blockedUntilMs = nowMs + RETRY_WINDOW_MS
        }
    }

    companion object {
        const val MAX_FAILURES = 3
        const val RETRY_WINDOW_MS = 60_000L
    }
}

/** True for the error codes that say the file itself cannot be decoded, so trying again cannot help. */
internal fun isDefinitiveExtractorFailure(errorCode: Int?): Boolean = errorCode in DEFINITIVE_ERROR_CODES

private val DEFINITIVE_ERROR_CODES = setOf(
    PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
    PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
    PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
    PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
)

/** The code of the [PlaybackException] this failure is or wraps, if any. */
private fun Throwable.playbackErrorCode(): Int? =
    generateSequence(this) { it.cause }.filterIsInstance<PlaybackException>().firstOrNull()?.errorCode
