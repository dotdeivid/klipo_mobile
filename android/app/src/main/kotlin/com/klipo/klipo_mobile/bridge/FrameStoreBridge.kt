package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.VideoEngine

/** Adapts the Pigeon [FrameStoreApi] to the [VideoEngine]. */
class FrameStoreBridge(private val engine: VideoEngine) : FrameStoreApi {
    override suspend fun extractFrame(uri: String, sourceUs: Long): String =
        mapMediaErrors { engine.extractFrame(uri, sourceUs) }

    override suspend fun deleteUnusedFrames(usedUris: List<String>) = engine.deleteUnusedFrames(usedUris)
}
