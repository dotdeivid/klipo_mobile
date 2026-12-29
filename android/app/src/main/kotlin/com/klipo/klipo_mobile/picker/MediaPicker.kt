package com.klipo.klipo_mobile.picker

import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/**
 * Opens the system pickers (videos and photos from the gallery, videos and
 * audio files from the file picker) and returns content:// URIs as they are. Files are never
 * copied. Must be created before the activity is started.
 */
class MediaPicker(private val activity: ComponentActivity) {
    private var pending: CancellableContinuation<List<String>>? = null

    private val single = activity.registerForActivityResult(PickVisualMedia()) { uri ->
        deliver(listOfNotNull(uri))
    }

    private val multiple = activity.registerForActivityResult(PickMultipleVisualMedia(MAX_ITEMS)) { uris ->
        deliver(uris)
    }

    private val audios = activity.registerForActivityResult(OpenMultipleDocuments()) { uris ->
        deliver(uris)
    }

    suspend fun pick(): String? = launch { single.launch(imagesAndVideos()) }.firstOrNull()

    /** Several videos and photos, in the order the user chose them; empty if cancelled. */
    suspend fun pickMany(): List<String> = launch { multiple.launch(imagesAndVideos()) }

    /**
     * Several audio files or videos (their sound is used), in the order the picker returns them; the file picker
     * keeps their real names. Empty if cancelled.
     */
    suspend fun pickAudios(): List<String> = launch { audios.launch(arrayOf("audio/*", "video/*")) }

    private suspend fun launch(start: () -> Unit): List<String> = suspendCancellableCoroutine { continuation ->
        pending?.resume(emptyList())
        pending = continuation
        continuation.invokeOnCancellation { if (pending === continuation) pending = null }
        start()
    }

    private fun deliver(uris: List<Uri>) {
        uris.forEach(::keepReadAccess)
        pending?.resume(uris.map { it.toString() })
        pending = null
    }

    private fun imagesAndVideos() =
        PickVisualMediaRequest.Builder().setMediaType(PickVisualMedia.ImageAndVideo).build()

    /** Keeps read access after a restart when the provider allows it. */
    private fun keepReadAccess(uri: Uri) {
        try {
            // Read here, not at construction: the activity has no context until attached.
            activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
            // Not persistable: access lasts until the app process ends.
        }
    }

    /** Releases the lasting read access to every file not in [uris]. */
    fun keepReadAccessOnly(uris: Set<String>) {
        val resolver = activity.contentResolver
        for (permission in resolver.persistedUriPermissions) {
            if (permission.uri.toString() in uris) continue
            try {
                resolver.releasePersistableUriPermission(permission.uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
                // Already gone.
            }
        }
    }

    private companion object {
        const val MAX_ITEMS = 20
    }
}
