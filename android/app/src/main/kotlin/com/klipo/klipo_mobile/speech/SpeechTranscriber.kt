package com.klipo.klipo_mobile.speech

import android.content.Context
import io.github.dotdeivid.tinyasr.TinyAsr
import io.github.dotdeivid.tinyasr.Word

/** Recognizes the words of a media file with tinyasr, on the device. */
class SpeechTranscriber(private val context: Context) {
    /** Whether the native recognizer loads on this device (it ships for ARM only). */
    val available: Boolean by lazy {
        try {
            System.loadLibrary("tinyasr_jni")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        }
    }

    /**
     * The words of [language] in the sound of [uri]. Blocking: call it from a background thread. The speech detector
     * is off, so singing over music is heard too. [isCancelled] is checked between decoded buffers.
     */
    fun transcribe(
        uri: String,
        packPath: String,
        vadPath: String,
        language: String,
        isCancelled: () -> Boolean,
    ): List<Word> {
        // Measured on a phone-class tablet: 4 threads take a 3.5-minute song from ~7 s to ~4 s; more gain little.
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, MAX_THREADS)
        TinyAsr.load(packPath, vadPath, threads = threads, vad = false).use { asr ->
            SpeechAudioDecoder(context, uri).use { audio ->
                return asr.transcribe(language, audio.asSequence(), isCancelled = isCancelled)
            }
        }
    }

    private companion object {
        const val MAX_THREADS = 4
    }
}
