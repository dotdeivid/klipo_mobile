package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ThumbnailService
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel

/** Adapts the Pigeon [ThumbnailApi] to the [ThumbnailService]. Runs on the main thread. */
class ThumbnailBridge(private val engine: ThumbnailService) : ThumbnailApi {
    private val scope = MainScope()
    private val thumbnailJobs = HashMap<Long, Deferred<ByteArray>>()
    private val earlyCancelledThumbnails = HashSet<Long>()
    private var lastStartedThumbnailId = -1L

    override suspend fun thumbnail(
        requestId: Long,
        uri: String,
        timeUs: Long,
        minShortEdgePx: Long,
        exact: Boolean,
    ): ByteArray {
        // Requests start in id order, so an unknown id above the last started
        // one means its cancel arrived before the request coroutine ran.
        lastStartedThumbnailId = requestId
        if (earlyCancelledThumbnails.remove(requestId)) throw cancelledError(requestId)
        val job = scope.async { engine.thumbnail(uri, timeUs, minShortEdgePx.toIntChecked("minShortEdgePx"), exact) }
        thumbnailJobs[requestId] = job
        return try {
            job.await()
        } catch (_: CancellationException) {
            throw cancelledError(requestId)
        } catch (e: EngineException) {
            throw e.toMediaError()
        } finally {
            thumbnailJobs.remove(requestId)
        }
    }

    override fun cancelThumbnail(requestId: Long) {
        val job = thumbnailJobs.remove(requestId)
        when {
            job != null -> job.cancel()
            requestId > lastStartedThumbnailId -> earlyCancelledThumbnails.add(requestId)
        }
    }

    fun dispose() = scope.cancel()

    private fun cancelledError(requestId: Long) =
        MediaApiError("cancelled", "Thumbnail request $requestId was cancelled")
}
