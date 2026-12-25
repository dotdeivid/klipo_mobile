package com.klipo.klipo_mobile.export

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.util.Log
import android.provider.MediaStore
import java.io.File
import java.io.IOException

/**
 * Where the export writes, and how it becomes a gallery video.
 *
 * On Android 11+ the encoder writes straight into a hidden gallery entry,
 * so the video is never copied (that matters for multi-GB files). Android 10
 * cannot open gallery files by path: it writes a temporary file first and
 * copies it into the gallery at the end.
 */
internal sealed class ExportOutput {
    /** File path the encoder writes to. */
    abstract val path: String

    /** Makes the video visible in the gallery and returns its URI. */
    abstract fun publish(): Uri

    /** Deletes whatever was written. Safe to call more than once. */
    abstract fun discard()

    /** How many times the output size must fit on the disk. */
    abstract val copies: Int

    /**
     * The gallery file is opened through MediaStore and handed to the encoder
     * as /proc/self/fd/N: opening its real path again fails with EEXIST.
     */
    private class Direct(
        private val context: Context,
        private val uri: Uri,
        private val descriptor: ParcelFileDescriptor,
    ) : ExportOutput() {
        override val path = "/proc/self/fd/${descriptor.fd}"
        override val copies = 1

        override fun publish(): Uri {
            descriptor.close()
            context.contentResolver.update(uri, published(), null, null)
            return uri
        }

        override fun discard() {
            runCatching { descriptor.close() }.onFailure { Log.w(TAG, "Cannot close the output descriptor", it) }
            context.contentResolver.delete(uri, null, null)
        }
    }

    private class ViaTempFile(private val context: Context, private val displayName: String) : ExportOutput() {
        private val file = File(tempDirectory(context).apply { mkdirs() }, "export.mp4")
        override val path: String = file.path
        override val copies = 2

        override fun publish(): Uri {
            val resolver = context.contentResolver
            val uri = insertPending(context, displayName)
            try {
                val output = resolver.openOutputStream(uri) ?: throw IOException("Cannot write the gallery entry")
                output.use { out -> file.inputStream().use { it.copyTo(out) } }
                resolver.update(uri, published(), null, null)
                return uri
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            } finally {
                file.delete()
            }
        }

        override fun discard() {
            file.delete()
        }
    }

    companion object {
        private const val TAG = "ExportOutput"

        fun create(context: Context, displayName: String): ExportOutput {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return ViaTempFile(context, displayName)
            val uri = insertPending(context, displayName)
            val descriptor = try {
                context.contentResolver.openFileDescriptor(uri, "rw")
            } catch (e: Exception) {
                Log.w(TAG, "Cannot open the gallery entry, using a temporary file", e)
                null
            }
            if (descriptor == null) {
                context.contentResolver.delete(uri, null, null)
                return ViaTempFile(context, displayName)
            }
            return Direct(context, uri, descriptor)
        }

        /** Temporary files of Android 10 exports; emptied before and after each one. */
        fun tempDirectory(context: Context) = File(context.cacheDir, "export")

        /** A gallery entry hidden from other apps until [published]. */
        private fun insertPending(context: Context, displayName: String): Uri {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, displayName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES)
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val collection = MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            return context.contentResolver.insert(collection, values)
                ?: throw IOException("Cannot create the gallery entry")
        }

        private fun published() = ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }
    }
}
