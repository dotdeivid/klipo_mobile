package com.klipo.klipo_mobile.gallery

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.database.ContentObserver
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.Bundle
import android.provider.MediaStore
import android.util.Size
import com.klipo.klipo_mobile.bridge.toIntChecked
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

/** Reads the device's photos and videos from MediaStore for the in-app gallery. */
class GalleryBridge(context: Context) : GalleryApi {
    private val resolver: ContentResolver = context.contentResolver
    // At most this many thumbnails decode at once, so a fast scroll does not flood the IO threads.
    private val thumbnailSlots = Semaphore(MAX_PARALLEL_THUMBNAILS)
    private val files: Uri = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL)
    private val watched = listOf(
        files,
        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
        MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
    )

    // The folder list is only rescanned after MediaStore reports a change; reopening the gallery reuses it.
    private val cacheLock = Any()
    private var cachedFolders: List<GalleryFolderMessage>? = null
    private var generation = 0
    private val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) = invalidateFolders()
    }

    init {
        // Photos and videos notify their own tables, which are not under the files one on every version.
        for (uri in watched) resolver.registerContentObserver(uri, true, observer)
    }

    /** Stops watching MediaStore; call when the bridge is detached. */
    fun dispose() {
        resolver.unregisterContentObserver(observer)
        invalidateFolders()
    }

    private fun invalidateFolders() = synchronized(cacheLock) {
        generation++
        cachedFolders = null
    }

    override suspend fun listFolders(): List<GalleryFolderMessage> {
        val startGeneration = synchronized(cacheLock) {
            cachedFolders?.let { return it }
            generation
        }
        val folders = scanFolders()
        // A change that landed during the scan makes this result possibly stale: return it but do not keep it.
        synchronized(cacheLock) { if (generation == startGeneration) cachedFolders = folders }
        return folders
    }

    private suspend fun scanFolders(): List<GalleryFolderMessage> = withContext(Dispatchers.IO) {
        // One pass over every photo and video: MediaProvider refuses aggregate projections (COUNT, MAX), so
        // there is no per-folder query; the result is cached until the library changes (see the observer).
        scanFoldersFully()
    }

    private fun scanFoldersFully(): List<GalleryFolderMessage> {
        val projection = arrayOf(
            MediaStore.Files.FileColumns._ID,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
            MediaStore.Files.FileColumns.BUCKET_ID,
            MediaStore.Files.FileColumns.BUCKET_DISPLAY_NAME,
        )
        // Newest first, so the first row of a bucket is its cover.
        val folders = LinkedHashMap<String, Folder>()
        resolver.query(files, projection, query(MEDIA_SELECTION, null, 0, 0), null)?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(projection[0])
            val typeColumn = cursor.getColumnIndexOrThrow(projection[1])
            val bucketColumn = cursor.getColumnIndexOrThrow(projection[2])
            val nameColumn = cursor.getColumnIndexOrThrow(projection[3])
            while (cursor.moveToNext()) {
                val bucket = cursor.getString(bucketColumn) ?: continue
                val folder = folders.getOrPut(bucket) {
                    val cover = itemUri(cursor.getLong(idColumn), cursor.getInt(typeColumn))
                    Folder(cursor.getString(nameColumn) ?: UNKNOWN_FOLDER, cover.toString())
                }
                folder.count++
            }
        }
        return folders.map { (id, folder) -> GalleryFolderMessage(id, folder.name, folder.count.toLong(), folder.cover) }
    }

    override suspend fun listItems(folderId: String, offset: Long, limit: Long): List<GalleryItemMessage> =
        withContext(Dispatchers.IO) {
            val projection = arrayOf(
                MediaStore.Files.FileColumns._ID,
                MediaStore.Files.FileColumns.MEDIA_TYPE,
                MediaStore.Video.VideoColumns.DURATION,
            )
            val selection = "$MEDIA_SELECTION AND ${MediaStore.Files.FileColumns.BUCKET_ID} = ?"
            val items = ArrayList<GalleryItemMessage>()
            val bundle = query(selection, arrayOf(folderId), offset.toIntChecked("offset"), limit.toIntChecked("limit"))
            resolver.query(files, projection, bundle, null)?.use { cursor ->
                val idColumn = cursor.getColumnIndexOrThrow(projection[0])
                val typeColumn = cursor.getColumnIndexOrThrow(projection[1])
                val durationColumn = cursor.getColumnIndexOrThrow(projection[2])
                while (cursor.moveToNext()) {
                    val type = cursor.getInt(typeColumn)
                    val isVideo = type == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
                    val duration = if (isVideo) cursor.getLong(durationColumn) else 0L
                    items += GalleryItemMessage(itemUri(cursor.getLong(idColumn), type).toString(), isVideo, duration)
                }
            }
            items
        }

    override suspend fun thumbnail(uri: String, sizePx: Long): ByteArray? = withContext(Dispatchers.IO) {
        thumbnailSlots.withPermit {
            var bitmap: Bitmap? = null
            // A cancelled request (a tile scrolled away) stops the provider's decode instead of finishing it.
            val signal = CancellationSignal()
            val registration = currentCoroutineContext().job.invokeOnCompletion { cause ->
                if (cause != null) signal.cancel()
            }
            try {
                val size = sizePx.toIntChecked("sizePx")
                bitmap = resolver.loadThumbnail(Uri.parse(uri), Size(size, size), signal)
                ByteArrayOutputStream().use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
                    out.toByteArray()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Deleted or unreadable file: the gallery shows a placeholder.
                null
            } finally {
                registration.dispose()
                bitmap?.recycle()
            }
        }
    }

    private fun itemUri(id: Long, type: Int): Uri {
        val base = if (type == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        return ContentUris.withAppendedId(base, id)
    }

    /** A query newest first; a [limit] of 0 means no limit. */
    private fun query(selection: String, args: Array<String>?, offset: Int, limit: Int) = Bundle().apply {
        putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
        if (args != null) putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args)
        putStringArray(ContentResolver.QUERY_ARG_SORT_COLUMNS, arrayOf(MediaStore.Files.FileColumns.DATE_ADDED))
        putInt(ContentResolver.QUERY_ARG_SORT_DIRECTION, ContentResolver.QUERY_SORT_DIRECTION_DESCENDING)
        if (limit > 0) {
            putInt(ContentResolver.QUERY_ARG_LIMIT, limit)
            putInt(ContentResolver.QUERY_ARG_OFFSET, offset)
        }
    }

    private class Folder(val name: String, val cover: String) {
        var count = 0
    }

    private companion object {
        const val MEDIA_SELECTION =
            "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN " +
                "(${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE}, ${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO})"
        /** A folder without a name; the app shows its own label for it. */
        const val UNKNOWN_FOLDER = ""
        const val JPEG_QUALITY = 80
        const val MAX_PARALLEL_THUMBNAILS = 4
    }
}
