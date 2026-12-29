package com.klipo.klipo_mobile.engine.thumbnails

import android.util.Log
import android.util.LruCache
import java.io.File
import java.security.MessageDigest

/**
 * Two-level cache of encoded thumbnails: an in-memory LRU bounded by bytes and
 * a directory on disk trimmed by size (oldest files first). Thread-safe.
 */
class ThumbnailCache(
    private val directory: File,
    memoryBytes: Int = 12 * 1024 * 1024,
    private val diskBytes: Long = 64L * 1024 * 1024,
) {
    private val memory = object : LruCache<String, ByteArray>(memoryBytes) {
        override fun sizeOf(key: String, value: ByteArray) = value.size
    }
    private val diskLock = Any()
    private var writesSinceTrim = 0

    /** Drops the in-memory level; thumbnails are read again from disk. */
    fun clearMemory() = memory.evictAll()

    fun get(key: String): ByteArray? {
        memory.get(key)?.let { return it }
        val file = fileFor(key)
        val bytes = synchronized(diskLock) {
            if (file.exists()) runCatching { file.readBytes() }.onFailure { Log.w(TAG, "Cannot read a cached thumbnail", it) }.getOrNull() else null
        } ?: return null
        file.setLastModified(System.currentTimeMillis())
        memory.put(key, bytes)
        return bytes
    }

    fun put(key: String, bytes: ByteArray) {
        memory.put(key, bytes)
        synchronized(diskLock) {
            runCatching {
                directory.mkdirs()
                val temp = File(directory, "${fileFor(key).name}.tmp")
                temp.writeBytes(bytes)
                temp.renameTo(fileFor(key))
            }.onFailure { Log.w(TAG, "Cannot write a cached thumbnail", it) }
            if (++writesSinceTrim >= TRIM_EVERY_WRITES) {
                writesSinceTrim = 0
                trimDisk()
            }
        }
    }

    /** Deletes the oldest files until the directory fits [diskBytes]. */
    fun trimDisk() {
        synchronized(diskLock) {
            val files = directory.listFiles()?.sortedBy { it.lastModified() } ?: return
            var total = files.sumOf { it.length() }
            for (file in files) {
                if (total <= diskBytes) break
                total -= file.length()
                file.delete()
            }
        }
    }

    private fun fileFor(key: String): File {
        val digest = MessageDigest.getInstance("SHA-1").digest(key.toByteArray())
        return File(directory, digest.joinToString("") { "%02x".format(it) } + ".jpg")
    }

    private companion object {
        const val TAG = "ThumbnailCache"
        const val TRIM_EVERY_WRITES = 50
    }
}
