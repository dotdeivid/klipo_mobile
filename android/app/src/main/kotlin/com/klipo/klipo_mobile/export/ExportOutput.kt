package com.klipo.klipo_mobile.export

import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.util.Log
import android.provider.MediaStore
import java.io.File
import java.io.IOException

/**
 * What an output is in MediaStore: a video in Movies or a sound in Music. Pure data, so the choice is testable
 * without a device.
 */
internal data class OutputSpec(
    val mimeType: String,
    /** Folder under the volume root the entry is saved in. */
    val relativePath: String,
    /** Extension of the temporary file Android 10 writes first. */
    val tempExtension: String,
    val isAudio: Boolean,
) {
    /** The MediaStore table of this kind of output. */
    fun collection(): Uri = if (isAudio) {
        MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    } else {
        MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    }

    companion object {
        // The values of Environment.DIRECTORY_MOVIES and DIRECTORY_MUSIC, spelled out so the spec works in JVM tests,
        // where the Android stubs do not hold them.
        val VIDEO = OutputSpec("video/mp4", "Movies", "mp4", isAudio = false)
        val AUDIO = OutputSpec("audio/mp4", "Music", "m4a", isAudio = true)

        fun of(audioOnly: Boolean) = if (audioOnly) AUDIO else VIDEO
    }
}

/**
 * Where the export writes, and how it becomes a gallery video (or a sound in Music).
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

    private class ViaTempFile(
        private val context: Context,
        private val displayName: String,
        private val spec: OutputSpec,
    ) : ExportOutput() {
        private val file = File(tempDirectory(context).apply { mkdirs() }, "export.${spec.tempExtension}")
        override val path: String = file.path
        override val copies = 2

        override fun publish(): Uri {
            val resolver = context.contentResolver
            val uri = insertPending(context, displayName, spec)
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

        fun create(context: Context, displayName: String, spec: OutputSpec = OutputSpec.VIDEO): ExportOutput {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return ViaTempFile(context, displayName, spec)
            val uri = insertPending(context, displayName, spec)
            val descriptor = try {
                context.contentResolver.openFileDescriptor(uri, "rw")
            } catch (e: Exception) {
                Log.w(TAG, "Cannot open the gallery entry, using a temporary file", e)
                null
            }
            if (descriptor == null) {
                context.contentResolver.delete(uri, null, null)
                return ViaTempFile(context, displayName, spec)
            }
            return Direct(context, uri, descriptor)
        }

        /** Temporary files of Android 10 exports; emptied before and after each one. */
        fun tempDirectory(context: Context) = File(context.cacheDir, "export")

        /** Deletes a video already published in the gallery; best effort. Used when the export lost a race with a cancel. */
        fun deletePublished(context: Context, uri: Uri) {
            runCatching { context.contentResolver.delete(uri, null, null) }
                .onFailure { Log.w(TAG, "Cannot delete the published output", it) }
        }

        /**
         * Deletes this app's gallery entries left hidden (IS_PENDING=1) by a process killed mid-export. Call it
         * before a batch starts, when none of this app's outputs is being written. Best effort: never throws.
         */
        fun deleteStalePending(context: Context) {
            for (spec in listOf(OutputSpec.VIDEO, OutputSpec.AUDIO)) {
                runCatching { deleteStalePending(context, spec) }
                    .onFailure { Log.w(TAG, "Cannot clean the stale pending entries", it) }
            }
        }

        private fun deleteStalePending(context: Context, spec: OutputSpec) {
            val resolver = context.contentResolver
            val collection = spec.collection()
            val ids = mutableListOf<Long>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val args = Bundle().apply {
                    putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_ONLY)
                    putString(ContentResolver.QUERY_ARG_SQL_SELECTION, "${MediaStore.MediaColumns.OWNER_PACKAGE_NAME} = ?")
                    putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(context.packageName))
                }
                resolver.query(collection, arrayOf(MediaStore.MediaColumns._ID), args, null)?.use { collectIds(it, ids) }
            } else {
                // Android 10 has no owner column, but hides the pending entries of other apps; ours are
                // the ones in the output's folder (Movies or Music).
                @Suppress("DEPRECATION")
                val pending = MediaStore.setIncludePending(collection)
                val selection = "${MediaStore.MediaColumns.IS_PENDING} = 1 AND ${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?"
                resolver.query(pending, arrayOf(MediaStore.MediaColumns._ID), selection, arrayOf("${spec.relativePath}/%"), null)
                    ?.use { collectIds(it, ids) }
            }
            for (id in ids) {
                val uri = ContentUris.withAppendedId(collection, id)
                runCatching { resolver.delete(uri, null, null) }
                    .onFailure { Log.w(TAG, "Cannot delete a stale pending entry", it) }
            }
        }

        private fun collectIds(cursor: Cursor, into: MutableList<Long>) {
            while (cursor.moveToNext()) into += cursor.getLong(0)
        }

        /** A gallery entry hidden from other apps until [published]. */
        private fun insertPending(context: Context, displayName: String, spec: OutputSpec): Uri {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, spec.mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, spec.relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            return context.contentResolver.insert(spec.collection(), values)
                ?: throw IOException("Cannot create the gallery entry")
        }

        private fun published() = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
    }
}
