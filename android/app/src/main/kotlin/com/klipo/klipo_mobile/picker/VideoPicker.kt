package com.klipo.klipo_mobile.picker

import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/**
 * Opens the system video picker and returns the content:// URI as is.
 * The video is never copied. Must be created before the activity is started.
 */
class VideoPicker(private val activity: ComponentActivity) {
    private var pending: CancellableContinuation<String?>? = null

    private val launcher = activity.registerForActivityResult(PickVisualMedia()) { uri ->
        uri?.let(::keepReadAccess)
        pending?.resume(uri?.toString())
        pending = null
    }

    suspend fun pick(): String? = suspendCancellableCoroutine { continuation ->
        pending?.resume(null)
        pending = continuation
        continuation.invokeOnCancellation { if (pending === continuation) pending = null }
        launcher.launch(PickVisualMediaRequest.Builder().setMediaType(PickVisualMedia.VideoOnly).build())
    }

    /** Keeps read access after a restart when the provider allows it. */
    private fun keepReadAccess(uri: Uri) {
        try {
            // Read here, not at construction: the activity has no context until attached.
            activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
            // Not persistable: access lasts until the app process ends.
        }
    }
}
