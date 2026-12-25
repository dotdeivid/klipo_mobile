package com.klipo.klipo_mobile.picker

import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/**
 * Opens the system video picker and returns content:// URIs as they are.
 * Videos are never copied. Must be created before the activity is started.
 */
class VideoPicker(private val activity: ComponentActivity) {
    private var pending: CancellableContinuation<List<String>>? = null

    private val single = activity.registerForActivityResult(PickVisualMedia()) { uri ->
        deliver(listOfNotNull(uri))
    }

    private val multiple = activity.registerForActivityResult(PickMultipleVisualMedia(MAX_VIDEOS)) { uris ->
        deliver(uris)
    }

    suspend fun pick(): String? = launch { single.launch(videoOnly()) }.firstOrNull()

    /** Several videos, in the order the user chose them; empty if cancelled. */
    suspend fun pickMany(): List<String> = launch { multiple.launch(videoOnly()) }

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

    private fun videoOnly() = PickVisualMediaRequest.Builder().setMediaType(PickVisualMedia.VideoOnly).build()

    /** Keeps read access after a restart when the provider allows it. */
    private fun keepReadAccess(uri: Uri) {
        try {
            // Read here, not at construction: the activity has no context until attached.
            activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
            // Not persistable: access lasts until the app process ends.
        }
    }

    private companion object {
        const val MAX_VIDEOS = 20
    }
}
