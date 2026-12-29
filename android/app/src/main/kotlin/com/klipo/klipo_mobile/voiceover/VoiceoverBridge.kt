package com.klipo.klipo_mobile.voiceover

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** Adapts the Pigeon [VoiceoverApi] to [MicPermission] and [VoiceRecorder]. */
class VoiceoverBridge(
    private val context: Context,
    private val permission: MicPermission,
    /** Lets the app clean the recordings no saved project references. */
    registerStorage: (File) -> Unit = {},
) : VoiceoverApi {
    private val voiceDirectory = File(context.filesDir, "voice").also(registerStorage)
    private val recorder = VoiceRecorder(context, voiceDirectory)

    override fun micStatus(): MicPermissionMessage = permission.status()

    override suspend fun micRequest(): MicPermissionMessage = permission.request()

    override fun openAppSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    override suspend fun start() = withContext(Dispatchers.IO) { recorder.start() }

    override suspend fun stop(): VoiceTakeMessage = withContext(Dispatchers.IO) {
        val take = recorder.stop()
        VoiceTakeMessage(take.uri, take.durationUs)
    }

    override suspend fun cancel() = withContext(Dispatchers.IO) { recorder.cancel() }

    override suspend fun deleteTake(uri: String) = withContext(Dispatchers.IO) {
        val path = Uri.parse(uri).takeIf { it.scheme == "file" }?.path ?: return@withContext
        // Canonical paths, so ".." or a symlink cannot reach outside the voice directory.
        val file = runCatching { File(path).canonicalFile }.getOrNull() ?: return@withContext
        val root = runCatching { voiceDirectory.canonicalFile }.getOrNull() ?: return@withContext
        if (file.parentFile == root && file.isFile) file.delete()
        Unit
    }

    fun dispose() = recorder.cancel()
}
