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

    /** The in-memory level only: never touches the disk, so it is safe where disk IO must be avoided. */
    fun getFromMemory(key: String): ByteArray? = memory.get(key)

    fun get(key: String): ByteArray? {
        memory.get(key)?.let { return it }
        val base = baseName(key)
        // Entries written before the extension followed the format are PNGs named .jpg: still read as they are.
        for (extension in EXTENSIONS) {
            val file = File(directory, base + extension)
            val bytes = synchronized(diskLock) {
                if (file.exists()) runCatching { file.readBytes() }.onFailure { Log.w(TAG, "Cannot read a cached thumbnail", it) }.getOrNull() else null
            } ?: continue
            file.setLastModified(System.currentTimeMillis())
            memory.put(key, bytes)
            return bytes
        }
        return null
    }

    /** Memory only: lets a concurrent request for the same frame find it without a decode. */
    fun putMemory(key: String, bytes: ByteArray) {
        memory.put(key, bytes)
    }

    fun put(key: String, bytes: ByteArray) {
        memory.put(key, bytes)
        synchronized(diskLock) {
            runCatching {
                directory.mkdirs()
                val target = File(directory, baseName(key) + thumbnailExtension(bytes))
                val temp = File(directory, "${target.name}.tmp")
                temp.writeBytes(bytes)
                temp.renameTo(target)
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

    // The SHA-1 of a key is worked out once: the same few keys are asked again on every scroll.
    private val names = LruCache<String, String>(NAME_CACHE_ENTRIES)

    private fun baseName(key: String): String = names.get(key) ?: run {
        val digest = MessageDigest.getInstance("SHA-1").digest(key.toByteArray())
        digest.joinToString("") { "%02x".format(it) }.also { names.put(key, it) }
    }

    private companion object {
        const val TAG = "ThumbnailCache"
        const val NAME_CACHE_ENTRIES = 512
        val EXTENSIONS = arrayOf(".png", ".jpg")
        const val TRIM_EVERY_WRITES = 50
    }
}

/** File extension for encoded thumbnail [bytes]: ".png" when they start with the PNG signature, else ".jpg". */
internal fun thumbnailExtension(bytes: ByteArray): String {
    val png = byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte())
    return if (bytes.size >= png.size && png.indices.all { bytes[it] == png[it] }) ".png" else ".jpg"
}
