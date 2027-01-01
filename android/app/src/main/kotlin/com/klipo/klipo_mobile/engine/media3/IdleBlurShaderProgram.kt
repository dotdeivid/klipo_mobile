package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.GlObjectsProvider
import androidx.media3.common.GlTextureInfo
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.GlShaderProgram
import java.util.Collections
import java.util.IdentityHashMap
import java.util.concurrent.Executor

/**
 * Wraps a blur [inner] so frames outside a blur span skip its two convolution passes: the input
 * texture is handed straight downstream and handed back upstream when released. The effect chain
 * stays the same, so live edits do not rebuild it. [isIdle] gets the frame's time and height.
 */
@OptIn(UnstableApi::class)
internal class IdleBlurShaderProgram(
    private val inner: GlShaderProgram,
    private val isIdle: (presentationTimeUs: Long, heightPx: Int) -> Boolean,
) : GlShaderProgram {
    private var inputListener: GlShaderProgram.InputListener? = null
    private var outputListener: GlShaderProgram.OutputListener? = null

    /** Textures forwarded without blurring, to tell their release from the blurred ones'. */
    private val bypassed: MutableSet<GlTextureInfo> = Collections.newSetFromMap(IdentityHashMap())

    /** Bypassed textures still downstream at the last flush: released late, they are neither blurred ones nor new credit. */
    private val flushed: MutableSet<GlTextureInfo> = Collections.newSetFromMap(IdentityHashMap())

    override fun setInputListener(listener: GlShaderProgram.InputListener) {
        inputListener = listener
        inner.setInputListener(listener)
    }

    override fun setOutputListener(listener: GlShaderProgram.OutputListener) {
        outputListener = listener
        inner.setOutputListener(listener)
    }

    override fun setErrorListener(executor: Executor, listener: GlShaderProgram.ErrorListener) =
        inner.setErrorListener(executor, listener)

    override fun queueInputFrame(glObjectsProvider: GlObjectsProvider, inputTexture: GlTextureInfo, presentationTimeUs: Long) {
        val output = outputListener
        if (output != null && isIdle(presentationTimeUs, inputTexture.height)) {
            bypassed += inputTexture
            output.onOutputFrameAvailable(inputTexture, presentationTimeUs)
        } else {
            inner.queueInputFrame(glObjectsProvider, inputTexture, presentationTimeUs)
        }
    }

    override fun releaseOutputFrame(outputTexture: GlTextureInfo) {
        if (bypassed.remove(outputTexture)) {
            inputListener?.onInputFrameProcessed(outputTexture)
            inputListener?.onReadyToAcceptInputFrame()
        } else if (flushed.remove(outputTexture)) {
            // From before the flush: upstream already took it back.
        } else {
            inner.releaseOutputFrame(outputTexture)
        }
    }

    override fun signalEndOfCurrentInputStream() = inner.signalEndOfCurrentInputStream()

    override fun flush() {
        // Kept across flushes: one still downstream from an earlier flush may
        // come back after this one. Entries leave on release.
        flushed += bypassed
        bypassed.clear()
        inner.flush()
    }

    override fun release() {
        bypassed.clear()
        flushed.clear()
        inner.release()
    }
}
