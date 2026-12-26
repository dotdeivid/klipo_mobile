package com.klipo.klipo_mobile.voiceover

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/** Reads and asks the microphone permission. Must be created before the activity starts. */
class MicPermission(private val activity: ComponentActivity) {
    private var pending: CancellableContinuation<MicPermissionMessage>? = null

    private val launcher = activity.registerForActivityResult(RequestPermission()) {
        pending?.resume(afterAsk())
        pending = null
    }

    private fun granted() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    /** What the app may do now, without asking. */
    fun status(): MicPermissionMessage =
        if (granted()) MicPermissionMessage.GRANTED else MicPermissionMessage.DENIED

    // Right after an ask, no rationale means Android will not show the dialog again.
    private fun afterAsk(): MicPermissionMessage = when {
        granted() -> MicPermissionMessage.GRANTED
        activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO) ->
            MicPermissionMessage.DENIED
        else -> MicPermissionMessage.PERMANENTLY_DENIED
    }

    suspend fun request(): MicPermissionMessage = suspendCancellableCoroutine { continuation ->
        pending?.resume(status())
        pending = continuation
        continuation.invokeOnCancellation { if (pending === continuation) pending = null }
        launcher.launch(Manifest.permission.RECORD_AUDIO)
    }
}
