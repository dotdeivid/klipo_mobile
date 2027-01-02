package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Log
import android.util.LruCache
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
        if (entry.stamp == UriStamp.read(context, uri)) {
            entry.checkedAtMs = now
            return entry.value
        }
        synchronized(entries) { entries.remove(uri) }
        return null
    }

    fun put(context: Context, uri: String, value: V) {
        val entry = Entry(UriStamp.read(context, uri), value, SystemClock.elapsedRealtime())
        synchronized(entries) { entries[uri] = entry }
    }

    private companion object {
        /** How long a checked entry is trusted before its stamp is read again. */
        const val REVALIDATE_MS = 3_000L
    }
}

private const val MEDIA_STORE_AUTHORITY = "media"

/**
 * The columns to read for a stamp: the size, then the last-modified one. MediaStore has no document columns
 * (`last_modified` does not exist there, so its stamp was always null); it keeps its own `date_modified`.
 */
internal fun stampColumns(authority: String?): Array<String> = arrayOf(
    OpenableColumns.SIZE,
    if (authority == MEDIA_STORE_AUTHORITY) {
        MediaStore.MediaColumns.DATE_MODIFIED
    } else {
        DocumentsContract.Document.COLUMN_LAST_MODIFIED
    },
)

internal fun formatStamp(size: Long?, modified: Long?): String? =
    if (size == null && modified == null) null else "$size:$modified"

/** The `size:lastModified` stamp that tells whether the file behind a URI changed. */
internal object UriStamp {
    private class Cached(val stamp: String?, val atMs: Long)

    private val recent = LruCache<String, Cached>(256)

    /** [read], but trusted for a few seconds: for callers that ask on every call (thumbnail keys). */
    fun readRecent(context: Context, uri: String): String? {
        val now = SystemClock.elapsedRealtime()
        recent.get(uri)?.let { if (now - it.atMs < RECENT_MS) return it.stamp }
        return read(context, uri).also { recent.put(uri, Cached(it, now)) }
    }

    fun clear() = recent.evictAll()

    /** Size and last-modified of the file, or null when the provider doesn't expose either. */
    fun read(context: Context, uri: String): String? {
        val parsed = Uri.parse(uri)
        val columns = stampColumns(parsed.authority)
        // A provider that rejects the modified column still tells the size.
        return query(context, parsed, columns) ?: query(context, parsed, arrayOf(columns[0]))
    }

    private fun query(context: Context, uri: Uri, columns: Array<String>): String? = runCatching {
        context.contentResolver.query(uri, columns, null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst()) return@use null
            val size = if (cursor.isNull(0)) null else cursor.getLong(0)
            val modified = if (columns.size < 2 || cursor.isNull(1)) null else cursor.getLong(1)
            formatStamp(size, modified)
        }
    }.getOrNull()

    private const val RECENT_MS = 3_000L
}

/**
 * What one read of a file's container tells: everything [MediaInfo], [AudioSource] and [SourceFormat] are made
 * of, so the file is opened once for all of them.
 */
internal class ContainerInfo(
    val isImage: Boolean,
    /** Longest track duration; 0 for pictures. */
    val durationUs: Long,
    /** The first video track, null when the file has none. */
    val video: VideoTrack?,
    val hasAudio: Boolean,
    /** Duration of the first audio track; null when there is no audio track or it declares none. */
    val audioDurationUs: Long?,
    /** Size as displayed (after rotation) for pictures; for videos see [video]. */
    val pictureWidth: Int = 0,
    val pictureHeight: Int = 0,
) {
    class VideoTrack(
        val mime: String,
        val width: Int,
        val height: Int,
        val rotationDegrees: Int,
        /** The track's declared bitrate; 0 when unknown. */
        val bitrate: Int,
        val frameRate: Float,
        /** Whether the track is HDR (PQ or HLG transfer). */
        val isHdr: Boolean = false,
    )

    /** The file's overall bitrate, worked out the first time it is needed (it opens the file again). */
    @Volatile
    var fileBitrate: Int? = null
}

/** Reads track metadata straight from the container, without decoding nor copying. */
internal class MediaProber(private val context: Context) {
    private val containers = UriReadCache<ContainerInfo>()

    /** Forgets the probed files (memory pressure); each is read again on its next use. */
    fun clearCaches() {
        containers.clear()
        UriStamp.clear()
        UriTypes.clear()
    }

    /** Stamp that changes when the file is edited; for keys of caches derived from its content. */
    fun stamp(uri: String): String? = UriStamp.readRecent(context, uri)

    fun probe(uri: String): MediaInfo {
        val info = container(uri)
        if (info.isImage) {
            return MediaInfo(uri, 0, info.pictureWidth, info.pictureHeight, rotationDegrees = 0, hasAudio = false, isImage = true)
        }
        val video = info.video
            ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No video track in $uri")
        if (info.durationUs <= 0) {
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Unknown duration for $uri")
        }
        return MediaInfo(
            uri = uri,
            durationUs = info.durationUs,
            width = video.width,
            height = video.height,
            rotationDegrees = video.rotationDegrees,
            hasAudio = info.hasAudio,
        )
    }

    /** Duration of the first audio track and the file's name. */
    fun probeAudio(uri: String): AudioSource {
        val info = container(uri)
        if (info.isImage) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri")
        val durationUs = info.audioDurationUs
            ?: throw EngineException(EngineErrorCode.NO_AUDIO, "No audio track in $uri")
        if (durationUs <= 0) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Unknown duration for $uri")
        return AudioSource(uri, displayName(uri), durationUs)
    }

    /** What the export needs to know about [uri]. */
    fun sourceFormat(uri: String): SourceFormat {
        val info = container(uri)
        if (info.isImage) return picture(info)
        val video = info.video
            ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No video track in $uri")
        val bitrate = if (video.bitrate > 0) video.bitrate else fileBitrate(info, uri)
        // KEY_ROTATION can be negative (-90) or above 360 on some containers; probe() already normalised it.
        val quarterTurn = video.rotationDegrees == 90 || video.rotationDegrees == 270
        return SourceFormat(
            displayWidth = if (quarterTurn) video.height else video.width,
            displayHeight = if (quarterTurn) video.width else video.height,
            hasAudio = info.hasAudio,
            durationUs = info.durationUs,
            videoMimeType = video.mime,
            videoBitrate = bitrate,
            isMp4 = UriTypes.of(context, uri) in SourceFormat.MP4_CONTAINERS,
            frameRate = video.frameRate,
        )
    }

    /** Whether [uri] has an HDR video track; false for pictures and for anything that cannot be read. */
    fun isHdr(uri: String): Boolean = runCatching { container(uri).video?.isHdr == true }.getOrDefault(false)

    private fun container(uri: String): ContainerInfo {
        containers.get(context, uri)?.let { return it }
        return readContainer(uri).also { containers.put(context, uri, it) }
    }

    private fun readContainer(uri: String): ContainerInfo {
        if (Pictures.isImage(context, uri)) {
            val (width, height) = Pictures.displaySize(context, uri)
            return ContainerInfo(true, 0, null, hasAudio = false, audioDurationUs = null, pictureWidth = width, pictureHeight = height)
        }
        val extractor = open(uri)
        try {
            var video: ContainerInfo.VideoTrack? = null
            var hasAudio = false
            var audioDurationUs: Long? = null
            var durationUs = 0L
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (format.containsKey(MediaFormat.KEY_DURATION)) {
                    durationUs = maxOf(durationUs, format.getLong(MediaFormat.KEY_DURATION))
                }
                when {
                    mime.startsWith("video/") && video == null -> video = videoTrack(mime, format)
                    mime.startsWith("audio/") -> {
                        if (!hasAudio && format.containsKey(MediaFormat.KEY_DURATION)) {
                            audioDurationUs = format.getLong(MediaFormat.KEY_DURATION)
                        }
                        hasAudio = true
                    }
                }
            }
            return ContainerInfo(false, durationUs, video, hasAudio, audioDurationUs)
        } finally {
            extractor.release()
        }
    }

    private fun videoTrack(mime: String, format: MediaFormat): ContainerInfo.VideoTrack {
        val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
        return ContainerInfo.VideoTrack(
            mime = mime,
            width = if (format.containsKey(MediaFormat.KEY_WIDTH)) format.getInteger(MediaFormat.KEY_WIDTH) else 0,
            height = if (format.containsKey(MediaFormat.KEY_HEIGHT)) format.getInteger(MediaFormat.KEY_HEIGHT) else 0,
            rotationDegrees = ((rotation % 360) + 360) % 360,
            bitrate = if (format.containsKey(MediaFormat.KEY_BIT_RATE)) format.getInteger(MediaFormat.KEY_BIT_RATE) else 0,
            frameRate = frameRateOf(format),
            isHdr = isHdrTransfer(
                if (format.containsKey(MediaFormat.KEY_COLOR_TRANSFER)) format.getInteger(MediaFormat.KEY_COLOR_TRANSFER) else null,
            ),
        )
    }

    /** The track's declared rate; an integer or a float depending on the file. */
    private fun frameRateOf(format: MediaFormat): Float {
        if (!format.containsKey(MediaFormat.KEY_FRAME_RATE)) return 0f
        return try {
            format.getFloat(MediaFormat.KEY_FRAME_RATE)
        } catch (e: ClassCastException) {
            format.getInteger(MediaFormat.KEY_FRAME_RATE).toFloat()
        }
    }

    /** A picture, reduced to [Pictures.MAX_LONG_SIDE] when it sets the output size. */
    private fun picture(info: ContainerInfo): SourceFormat {
        val width = info.pictureWidth
        val height = info.pictureHeight
        val scale = minOf(1.0, Pictures.MAX_LONG_SIDE.toDouble() / maxOf(width, height))
        fun even(value: Double) = maxOf(2, evenPixels(value))
        return SourceFormat(
            durationUs = Long.MAX_VALUE,
            videoMimeType = "image/*",
            videoBitrate = SourceFormat.PICTURE_BITRATE,
            isMp4 = false,
            displayWidth = even(width * scale),
            displayHeight = even(height * scale),
            hasAudio = false,
            isImage = true,
        )
    }

    /** Overall bitrate (video plus audio): an upper bound for the video. Worked out once per read. */
    private fun fileBitrate(info: ContainerInfo, uri: String): Int {
        info.fileBitrate?.let { return it }
        return computeFileBitrate(Uri.parse(uri), info.durationUs).also { info.fileBitrate = it }
    }

    private fun computeFileBitrate(uri: Uri, durationUs: Long): Int {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)
                ?.toIntOrNull()?.let { return it }
        } catch (e: Exception) {
            // Fall back to the file size below.
            Log.w(TAG, "Cannot read the bitrate of $uri", e)
        } finally {
            retriever.release()
        }
        val bytes = context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: 0L
        if (bytes <= 0 || durationUs <= 0) return 0
        return (bytes * 8 * 1_000_000 / durationUs).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    private fun open(uri: String): MediaExtractor {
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

    private fun displayName(uri: String): String {
        val name = runCatching {
            context.contentResolver
                .query(Uri.parse(uri), arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        }.getOrNull() ?: Uri.parse(uri).lastPathSegment ?: "Audio"
        return name.substringBeforeLast('.').ifEmpty { name }
    }

    private companion object {
        const val TAG = "MediaProber"
    }
}

/** Whether a track's color transfer ([MediaFormat.KEY_COLOR_TRANSFER]) is PQ or HLG. */
internal fun isHdrTransfer(transfer: Int?): Boolean =
    transfer == MediaFormat.COLOR_TRANSFER_ST2084 || transfer == MediaFormat.COLOR_TRANSFER_HLG
