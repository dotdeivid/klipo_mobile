package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.MediaInfo

/** Reads track metadata straight from the container, without decoding nor copying. */
internal object MediaProber {
    fun probe(context: Context, uri: String): MediaInfo {
        val extractor = MediaExtractor()
        try {
            try {
                extractor.setDataSource(context, Uri.parse(uri), null)
            } catch (e: SecurityException) {
                throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
            } catch (e: Exception) {
                throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
            }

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
}
