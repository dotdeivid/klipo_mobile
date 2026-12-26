package com.klipo.klipo_mobile.picker

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import com.klipo.klipo_mobile.bridge.MediaAccessMessage
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/** Which permissions give access to photos and videos, and what a set of grants means. */
object MediaAccessRules {
    /** Permissions to ask for on [sdk]. */
    fun permissions(sdk: Int): List<String> = when {
        sdk >= 34 -> listOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VIDEO,
            Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
        )
        sdk >= 33 -> listOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO)
        else -> listOf(Manifest.permission.READ_EXTERNAL_STORAGE)
    }

    /** What the [granted] permissions allow on [sdk]. */
    fun access(sdk: Int, granted: Set<String>): MediaAccessMessage {
        if (sdk < 33) {
            return if (Manifest.permission.READ_EXTERNAL_STORAGE in granted) {
                MediaAccessMessage.FULL
            } else {
                MediaAccessMessage.DENIED
            }
        }
        val images = Manifest.permission.READ_MEDIA_IMAGES in granted
        val videos = Manifest.permission.READ_MEDIA_VIDEO in granted
        return when {
            images && videos -> MediaAccessMessage.FULL
            // Photos only or videos only still lets the gallery show what was granted.
            images || videos -> MediaAccessMessage.PARTIAL
            sdk >= 34 && Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED in granted -> MediaAccessMessage.PARTIAL
            else -> MediaAccessMessage.DENIED
        }
    }
}

/** Reads and asks the permission to read photos and videos. Must be created before the activity starts. */
class MediaPermission(private val activity: ComponentActivity) {
    private var pending: CancellableContinuation<MediaAccessMessage>? = null

    private val launcher = activity.registerForActivityResult(RequestMultiplePermissions()) {
        pending?.resume(status())
        pending = null
    }

    fun status(): MediaAccessMessage {
        val sdk = Build.VERSION.SDK_INT
        val granted = MediaAccessRules.permissions(sdk)
            .filter { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
            .toSet()
        return MediaAccessRules.access(sdk, granted)
    }

    suspend fun request(): MediaAccessMessage = suspendCancellableCoroutine { continuation ->
        pending?.resume(status())
        pending = continuation
        continuation.invokeOnCancellation { if (pending === continuation) pending = null }
        launcher.launch(MediaAccessRules.permissions(Build.VERSION.SDK_INT).toTypedArray())
    }
}
