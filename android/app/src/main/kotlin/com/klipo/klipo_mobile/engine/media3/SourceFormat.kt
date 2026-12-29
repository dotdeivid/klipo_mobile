package com.klipo.klipo_mobile.engine.media3

/**
 * What the export needs to know about a source (video or picture) to choose how to write it. Derived from the
 * container read by [MediaProber].
 */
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
        val MP4_CONTAINERS = setOf("video/mp4", "video/quicktime", "video/3gpp")

        /** Bitrate for videos made only of pictures: enough for sharp 1080p. */
        const val PICTURE_BITRATE = 8_000_000
    }
}
