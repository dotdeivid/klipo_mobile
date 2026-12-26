package com.klipo.klipo_mobile.engine

import android.graphics.Bitmap
import android.net.Uri
import java.io.File
import java.util.UUID

/**
 * Private files of one directory that saved projects reference: freeze-frame
 * JPEGs, and (another instance) voice-over recordings. A file lives as long
 * as a saved project references it.
 */
class FrameStore(private val directory: File) {
    /** Writes [bitmap] as a high-quality JPEG and returns its file:// URI. */
    fun save(bitmap: Bitmap): String {
        directory.mkdirs()
        val file = File(directory, "${UUID.randomUUID()}.jpg")
        file.outputStream().use { out ->
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)) {
                throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot save the frame")
            }
        }
        return Uri.fromFile(file).toString()
    }

    /**
     * Deletes the frames whose URI is not in [usedUris], except those written
     * less than [graceMs] ago (they may belong to a project not saved yet).
     * Returns how many were deleted.
     */
    fun deleteUnused(usedUris: Collection<String>, nowMs: Long, graceMs: Long = GRACE_MS): Int {
        val used = usedUris.mapNotNull { runCatching { java.net.URI(it).path }.getOrNull() }.toSet()
        var deleted = 0
        for (file in directory.listFiles().orEmpty()) {
            if (file.absolutePath in used || nowMs - file.lastModified() < graceMs) continue
            if (file.delete()) deleted++
        }
        return deleted
    }

    companion object {
        const val JPEG_QUALITY = 95
        const val GRACE_MS = 60L * 60 * 1000
    }
}
