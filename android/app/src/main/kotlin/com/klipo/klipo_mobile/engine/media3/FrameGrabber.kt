package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.coroutines.coroutineContext
import kotlin.math.ceil

/**
 * Extracts small video frames, or the picture itself for a photo. Keeps one retriever per source (they are slow
 * to open and not thread-safe) and evicts the least recently used ones.
 */
internal class FrameGrabber(
    private val context: Context,
    private val releaseScope: CoroutineScope,
) {
    private class Source(val retriever: MediaMetadataRetriever, val longToShortRatio: Double) {
        val lock = Mutex()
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
            coroutineContext.ensureActive()
            // The frame is scaled to fit a square box: its short edge becomes
            // box / ratio, whatever the orientation.
            val box = ceil(minShortEdgePx * source.longToShortRatio).toInt()
            val option = if (exact) {
                MediaMetadataRetriever.OPTION_CLOSEST
            } else {
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            }
            source.retriever.getScaledFrameAtTime(timeUs, option, box, box)
                ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No frame at $timeUs us in $uri")
        }
    }

    fun release() {
        synchronized(sources) {
            sources.values.forEach(::releaseLater)
            sources.clear()
        }
    }

    private fun sourceFor(uri: String): Source {
        synchronized(sources) { sources[uri]?.let { return it } }
        // Opening reads the file, which can be slow: thumbnails of other
        // sources keep coming meanwhile.
        val opened = open(uri)
        synchronized(sources) {
            // Opened at the same time by another thumbnail: keep one.
            sources[uri]?.let {
                releaseLater(opened)
                return it
            }
            sources[uri] = opened
            return opened
        }
    }

    private fun open(uri: String): Source {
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
        val ratio = if (width > 0 && height > 0) {
            maxOf(width, height).toDouble() / minOf(width, height)
        } else {
            1.0
        }
        return Source(retriever, ratio)
    }

    /** Releases after any running extraction on that source finishes. */
    private fun releaseLater(source: Source) {
        releaseScope.launch { source.lock.withLock { source.retriever.release() } }
    }

    private companion object {
        const val MAX_SOURCES = 4

        /** Long side, in short edges, a picture is decoded at: covers panoramas. */
        const val PICTURE_BOX = 3
    }
}
