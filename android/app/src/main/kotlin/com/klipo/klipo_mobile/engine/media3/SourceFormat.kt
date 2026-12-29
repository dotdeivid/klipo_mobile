package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.util.Log
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException

/** What the export needs to know about a source (video or picture) to choose how to write it. */
internal data class SourceFormat(
    val durationUs: Long,
    val videoMimeType: String,
    /** Video bitrate, or an estimate of it from the whole file. */
    val videoBitrate: Int,
    /** MP4-family container, which supports trimming with an edit list. */
    val isMp4: Boolean,
    /** Size as displayed, i.e. after applying the rotation. */
    val displayWidth: Int,
    val displayHeight: Int,
    val hasAudio: Boolean,
    val isImage: Boolean = false,
    /** Frames per second of the video; 0 when unknown (and for pictures). */
    val frameRate: Float = 0f,
) {
    companion object {
        private val MP4_CONTAINERS = setOf("video/mp4", "video/quicktime", "video/3gpp")

        /** Bitrate for videos made only of pictures: enough for sharp 1080p. */
        private const val PICTURE_BITRATE = 8_000_000

        private val cache = UriReadCache<SourceFormat>()

        fun clearCache() = cache.clear()

        fun read(context: Context, uri: String): SourceFormat {
            cache.get(context, uri)?.let { return it }
            return readUncached(context, uri).also { cache.put(context, uri, it) }
        }

        private fun readUncached(context: Context, uri: String): SourceFormat {
            if (Pictures.isImage(context, uri)) return picture(context, uri)
            val parsed = Uri.parse(uri)
            val extractor = MediaExtractor()
            try {
                try {
                    extractor.setDataSource(context, parsed, null)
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
                    if (format.containsKey(MediaFormat.KEY_DURATION)) {
                        durationUs = maxOf(durationUs, format.getLong(MediaFormat.KEY_DURATION))
                    }
                    val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                    if (video == null && mime.startsWith("video/")) video = format
                    if (mime.startsWith("audio/")) hasAudio = true
                }
                val videoFormat = video
                    ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "No video track in $uri")
                val trackBitrate = if (videoFormat.containsKey(MediaFormat.KEY_BIT_RATE)) {
                    videoFormat.getInteger(MediaFormat.KEY_BIT_RATE)
                } else {
                    0
                }
                val width = videoFormat.getInteger(MediaFormat.KEY_WIDTH)
                val height = videoFormat.getInteger(MediaFormat.KEY_HEIGHT)
                val rotation = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                    videoFormat.getInteger(MediaFormat.KEY_ROTATION)
                } else {
                    0
                }
                // KEY_ROTATION can be negative (-90) or above 360 on some containers.
                val quarterTurn = (((rotation % 360) + 360) % 360).let { it == 90 || it == 270 }
                return SourceFormat(
                    displayWidth = if (quarterTurn) height else width,
                    displayHeight = if (quarterTurn) width else height,
                    hasAudio = hasAudio,
                    durationUs = durationUs,
                    videoMimeType = videoFormat.getString(MediaFormat.KEY_MIME)!!,
                    videoBitrate = if (trackBitrate > 0) trackBitrate else fileBitrate(context, parsed, durationUs),
                    isMp4 = context.contentResolver.getType(parsed) in MP4_CONTAINERS,
                    frameRate = frameRateOf(videoFormat),
                )
            } finally {
                extractor.release()
            }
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
        private fun picture(context: Context, uri: String): SourceFormat {
            val (width, height) = Pictures.displaySize(context, uri)
            val scale = minOf(1.0, Pictures.MAX_LONG_SIDE.toDouble() / maxOf(width, height))
            fun even(value: Double) = maxOf(2, evenPixels(value))
            return SourceFormat(
                durationUs = Long.MAX_VALUE,
                videoMimeType = "image/*",
                videoBitrate = PICTURE_BITRATE,
                isMp4 = false,
                displayWidth = even(width * scale),
                displayHeight = even(height * scale),
                hasAudio = false,
                isImage = true,
            )
        }

        /** Overall bitrate (video plus audio): an upper bound for the video. */
        private fun fileBitrate(context: Context, uri: Uri, durationUs: Long): Int {
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(context, uri)
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)
                    ?.toIntOrNull()?.let { return it }
            } catch (e: Exception) {
                // Fall back to the file size below.
                Log.w("SourceFormat", "Cannot read the bitrate of $uri", e)
            } finally {
                retriever.release()
            }
            val bytes = context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: 0L
            if (bytes <= 0 || durationUs <= 0) return 0
            return (bytes * 8 * 1_000_000 / durationUs).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        }
    }
}
