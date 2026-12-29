package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.MediaInfo

/**
 * Thread-safe, bounded LRU cache of successful reads, keyed by URI. An entry is dropped when the
 * file's size / last-modified stamp changes; when no stamp is available it is kept (picker URIs
 * are immutable content). Failures are never stored: callers only [put] results they got.
 */
internal class UriReadCache<V : Any>(private val maxEntries: Int = 64) {
    private class Entry<V>(val stamp: String?, val value: V, @Volatile var checkedAtMs: Long)

    private val entries = object : LinkedHashMap<String, Entry<V>>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Entry<V>>?) = size > maxEntries
    }

    fun clear() = synchronized(entries) { entries.clear() }

    fun get(context: Context, uri: String): V? {
        val entry = synchronized(entries) { entries[uri] } ?: return null
        // The stamp costs a provider query: a read just checked or stored is trusted for a few seconds.
        val now = SystemClock.elapsedRealtime()
        if (now - entry.checkedAtMs < REVALIDATE_MS) return entry.value
        if (entry.stamp == stampOf(context, uri)) {
            entry.checkedAtMs = now
            return entry.value
        }
        synchronized(entries) { entries.remove(uri) }
        return null
    }

    fun put(context: Context, uri: String, value: V) {
        val entry = Entry(stampOf(context, uri), value, SystemClock.elapsedRealtime())
        synchronized(entries) { entries[uri] = entry }
    }

    private companion object {
        /** How long a checked entry is trusted before its stamp is read again. */
        const val REVALIDATE_MS = 3_000L
    }

    /** `size:lastModified` of the file, or null when the provider doesn't expose either. */
    private fun stampOf(context: Context, uri: String): String? = runCatching {
        context.contentResolver
            .query(
                Uri.parse(uri),
                arrayOf(OpenableColumns.SIZE, DocumentsContract.Document.COLUMN_LAST_MODIFIED),
                null, null, null,
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return@use null
                val size = if (cursor.isNull(0)) null else cursor.getLong(0)
                val modified = if (cursor.isNull(1)) null else cursor.getLong(1)
                if (size == null && modified == null) null else "$size:$modified"
            }
    }.getOrNull()
}

/** Reads track metadata straight from the container, without decoding nor copying. */
internal object MediaProber {
    private val probeCache = UriReadCache<MediaInfo>()
    private val audioCache = UriReadCache<AudioSource>()

    /** Forgets the probed files (memory pressure); each is read again on its next use. */
    fun clearCaches() {
        probeCache.clear()
        audioCache.clear()
    }

    fun probe(context: Context, uri: String): MediaInfo {
        probeCache.get(context, uri)?.let { return it }
        return probeUncached(context, uri).also { probeCache.put(context, uri, it) }
    }

    private fun probeUncached(context: Context, uri: String): MediaInfo {
        if (Pictures.isImage(context, uri)) {
            val (width, height) = Pictures.displaySize(context, uri)
            return MediaInfo(uri, 0, width, height, rotationDegrees = 0, hasAudio = false, isImage = true)
        }
        val extractor = open(context, uri)
        try {

            var video: MediaFormat? = null
            var hasAudio = false
            var durationUs = 0L
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (format.containsKey(MediaFormat.KEY_DURATION)) {
                    durationUs = maxOf(durationUs, format.getLong(MediaFormat.KEY_DURATION))
                }
                when {
                    mime.startsWith("video/") && video == null -> video = format
                    mime.startsWith("audio/") -> hasAudio = true
                }
            }

            val videoFormat = video
                ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No video track in $uri")
            if (durationUs <= 0) {
                throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Unknown duration for $uri")
            }
            val rotation = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                videoFormat.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                0
            }
            return MediaInfo(
                uri = uri,
                durationUs = durationUs,
                width = videoFormat.getInteger(MediaFormat.KEY_WIDTH),
                height = videoFormat.getInteger(MediaFormat.KEY_HEIGHT),
                rotationDegrees = ((rotation % 360) + 360) % 360,
                hasAudio = hasAudio,
            )
        } finally {
            extractor.release()
        }
    }

    /** Duration of the first audio track and the file's name. */
    fun probeAudio(context: Context, uri: String): AudioSource {
        audioCache.get(context, uri)?.let { return it }
        return probeAudioUncached(context, uri).also { audioCache.put(context, uri, it) }
    }

    private fun probeAudioUncached(context: Context, uri: String): AudioSource {
        val extractor = open(context, uri)
        val durationUs = try {
            (0 until extractor.trackCount)
                .map { extractor.getTrackFormat(it) }
                .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                ?.takeIf { it.containsKey(MediaFormat.KEY_DURATION) }
                ?.getLong(MediaFormat.KEY_DURATION)
                ?: throw EngineException(EngineErrorCode.NO_AUDIO, "No audio track in $uri")
        } finally {
            extractor.release()
        }
        if (durationUs <= 0) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Unknown duration for $uri")
        return AudioSource(uri, displayName(context, uri), durationUs)
    }

    private fun open(context: Context, uri: String): MediaExtractor {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(context, Uri.parse(uri), null)
        } catch (e: SecurityException) {
            extractor.release()
            throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
        } catch (e: Exception) {
            extractor.release()
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
        }
        return extractor
    }

    private fun displayName(context: Context, uri: String): String {
        val name = runCatching {
            context.contentResolver
                .query(Uri.parse(uri), arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        }.getOrNull() ?: Uri.parse(uri).lastPathSegment ?: "Audio"
        return name.substringBeforeLast('.').ifEmpty { name }
    }
}
