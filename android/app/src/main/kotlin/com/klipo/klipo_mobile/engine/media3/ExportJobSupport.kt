package com.klipo.klipo_mobile.engine.media3

import android.os.Handler
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.isOutOfSpace

/** What every Transformer-based export job shares: reporting progress and mapping failures. */

/** Reports the progress of [current] every [PROGRESS_INTERVAL_MS] until it is gone (null). */
@OptIn(UnstableApi::class)
internal class ProgressPoller(
    private val handler: Handler,
    private val listener: ExportListener,
    private val current: () -> Transformer?,
) : Runnable {
    private val progress = ProgressHolder()

    override fun run() {
        val transformer = current() ?: return
        if (transformer.getProgress(progress) == Transformer.PROGRESS_STATE_AVAILABLE) {
            listener.onProgress(progress.progress)
        }
        handler.postDelayed(this, PROGRESS_INTERVAL_MS)
    }

    private companion object {
        const val PROGRESS_INTERVAL_MS = 250L
    }
}

@OptIn(UnstableApi::class)
internal fun ExportException.toEngineException(): EngineException {
    val code = when {
        errorCode == ExportException.ERROR_CODE_IO_NO_PERMISSION ||
            errorCode == ExportException.ERROR_CODE_IO_FILE_NOT_FOUND -> EngineErrorCode.PERMISSION_LOST
        errorCode == ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED ||
            errorCode == ExportException.ERROR_CODE_ENCODING_FORMAT_UNSUPPORTED -> EngineErrorCode.UNSUPPORTED_FILE
        isOutOfSpace() -> EngineErrorCode.NO_SPACE
        else -> EngineErrorCode.EXPORT_FAILED
    }
    return EngineException(code, message ?: errorCodeName, this)
}
