package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.provider.OpenableColumns
import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.MediaInfo

/** Reads track metadata straight from the container, without decoding nor copying. */
internal object MediaProber {
    fun probe(context: Context, uri: String): MediaInfo {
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
