package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener

/**
 * Writes only the sound of [audios] as AAC in an .m4a: the same mix the video export hears (each audio with its
 * trim, volume, fades and speed at its place, in stereo, through the master limiter), with no video track.
 */
@OptIn(UnstableApi::class)
internal class Media3AudioExportJob(
    private val context: Context,
    private val audios: List<EngineClip>,
    private val outputPath: String,
    private val listener: ExportListener,
) : ExportJob, Transformer.Listener {

    private val handler = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var finished = false

    private val progressPoller = ProgressPoller(handler, listener) { transformer }

    fun start() {
        val built = Transformer.Builder(context)
            .setLooper(Looper.getMainLooper())
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(this)
            .build()
        transformer = built
        try {
            built.start(buildComposition(), outputPath)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Audio export could not start", e)
            finish { listener.onFailed(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Export failed", e)) }
            return
        }
        handler.post(progressPoller)
    }

    override fun cancel() {
        if (finished) return
        finished = true
        handler.removeCallbacksAndMessages(null)
        transformer?.cancel()
        transformer = null
    }

    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
        finish { listener.onCompleted(emptyList()) }
    }

    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
        Log.w(TAG, "Audio export failed", exportException)
        finish { listener.onFailed(exportException.toEngineException()) }
    }

    private fun buildComposition(): Composition {
        val sequence = buildAudioSequence(audios, declareDuration = false) { _, audio ->
            listOf(stereoMix()) + audio.audioEffects()
        }
        return Composition.Builder(listOf(sequence))
            .setEffects(Effects(listOf<AudioProcessor>(MasterLimiter()), emptyList()))
            .build()
    }

    private inline fun finish(report: () -> Unit) {
        if (finished) return
        finished = true
        handler.removeCallbacksAndMessages(null)
        transformer = null
        report()
    }

    private companion object {
        const val TAG = "Media3AudioExportJob"
    }
}
