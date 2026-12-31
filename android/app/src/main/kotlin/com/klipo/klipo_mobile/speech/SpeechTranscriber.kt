package com.klipo.klipo_mobile.speech

import android.content.Context
import io.github.dotdeivid.tinyasr.TinyAsr
import io.github.dotdeivid.tinyasr.Word
import kotlinx.coroutines.asCoroutineDispatcher
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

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

    // One thread for all recognition, so the models kept below are only touched from it. Not pinned to the fast
    // cores (TinyAsr.pinToBigCores): on a 1+3+4-core tablet it pins to the single fastest core and gives one thread,
    // which took a song from ~5 s to ~11 s.
    private val executor = ScheduledThreadPoolExecutor(1) { task ->
        Thread(task, "speech").apply { isDaemon = true }
    }.apply {
        // After dispose, pending delayed releases need not run: the one it queues frees everything.
        executeExistingDelayedTasksAfterShutdownPolicy = false
    }

    /** Where [transcribe] must run. */
    val dispatcher = executor.asCoroutineDispatcher()

    // Measured on a phone-class tablet: 4 threads take a 3.5-minute song from ~7 s to ~4 s; more gain little.
    private val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, MAX_THREADS)

    // The last models loaded, kept a little while: syncing several songs in a row loads them once.
    private var loaded: Loaded? = null

    private class Loaded(val packPath: String, val vadPath: String, val vad: Boolean, val asr: TinyAsr) {
        var release: ScheduledFuture<*>? = null
    }

    /**
     * The words of [language] in the sound of [uri]. Call it on [dispatcher]. With [vad] the speech detector skips what
     * is not speech; without it singing over music is heard too. [isCancelled] is checked between decoded buffers.
     */
    fun transcribe(
        uri: String,
        packPath: String,
        vadPath: String,
        language: String,
        vad: Boolean,
        isCancelled: () -> Boolean,
    ): List<Word> {
        val asr = modelsFor(packPath, vadPath, vad)
        try {
            SpeechAudioDecoder(context, uri).use { audio ->
                return asr.transcribe(language, audio.asSequence(), isCancelled = isCancelled)
            }
        } finally {
            // Disposed meanwhile: the release it queued frees the models.
            if (!executor.isShutdown) {
                loaded?.release = executor.schedule(::release, KEEP_SECONDS, TimeUnit.SECONDS)
            }
        }
    }

    private fun modelsFor(packPath: String, vadPath: String, vad: Boolean): TinyAsr {
        loaded?.let { current ->
            current.release?.cancel(false)
            if (current.packPath == packPath && current.vadPath == vadPath && current.vad == vad) return current.asr
            release()
        }
        val asr = TinyAsr.load(packPath, vadPath, threads = threads, vad = vad)
        loaded = Loaded(packPath, vadPath, vad, asr)
        return asr
    }

    // Runs on [executor] only, so never during a recognition.
    private fun release() {
        loaded?.asr?.close()
        loaded = null
    }

    /** Frees the models now, without waiting (memory is short). */
    fun trimMemory() {
        executor.execute(::release)
    }

    /** Frees everything; no recognition after this. */
    fun dispose() {
        executor.execute(::release)
        executor.shutdown()
    }

    private companion object {
        const val MAX_THREADS = 4
        const val KEEP_SECONDS = 60L
    }
}
