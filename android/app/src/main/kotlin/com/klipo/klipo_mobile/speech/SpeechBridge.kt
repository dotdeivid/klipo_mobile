package com.klipo.klipo_mobile.speech

import com.klipo.klipo_mobile.engine.EngineException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive

/** Adapts the Pigeon [SpeechApi] to the [SpeechTranscriber]. Runs on the main thread; the work runs off it. */
class SpeechBridge(private val transcriber: SpeechTranscriber) : SpeechApi {
    private val scope = MainScope()
    private val jobs = HashMap<Long, Deferred<List<SpeechWordMessage>>>()
    private val earlyCancelled = HashSet<Long>()
    private var lastStarted = -1L

    override fun available(): Boolean = transcriber.available

    override suspend fun transcribe(
        requestId: Long,
        uri: String,
        packPath: String,
        vadPath: String,
        language: String,
        vad: Boolean,
    ): List<SpeechWordMessage> {
        if (!transcriber.available) throw SpeechApiError("unavailable", "No speech recognizer on this device")
        // Requests start in id order, so an unknown id above the last started one means its cancel came first.
        lastStarted = requestId
        if (earlyCancelled.remove(requestId)) throw cancelled(requestId)
        val job = scope.async(transcriber.dispatcher) {
            transcriber.transcribe(uri, packPath, vadPath, language, vad) { !isActive }
                .also { ensureActive() }
                .map { SpeechWordMessage(it.text, (it.start * 1e6).toLong(), (it.end * 1e6).toLong()) }
        }
        jobs[requestId] = job
        return try {
            job.await()
        } catch (_: CancellationException) {
            // The native work only notices at its next chunk: answer once it has stopped, so the next request never
            // runs beside it (twice the memory and the cores).
            job.join()
            throw cancelled(requestId)
        } catch (e: EngineException) {
            throw SpeechApiError(e.code.wireName, e.message)
        } catch (e: IllegalStateException) {
            throw SpeechApiError("models", e.message)
        } finally {
            jobs.remove(requestId)
        }
    }

    override fun cancel(requestId: Long) {
        val job = jobs.remove(requestId)
        when {
            job != null -> job.cancel()
            requestId > lastStarted -> earlyCancelled.add(requestId)
        }
    }

    /** Frees the loaded models (memory is short). */
    fun trimMemory() = transcriber.trimMemory()

    fun dispose() {
        scope.cancel()
        transcriber.dispose()
    }

    private fun cancelled(requestId: Long) = SpeechApiError("cancelled", "Speech request $requestId was cancelled")
}
