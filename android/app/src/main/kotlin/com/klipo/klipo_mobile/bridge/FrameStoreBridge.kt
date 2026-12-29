package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.PrivateFiles
import com.klipo.klipo_mobile.engine.ThumbnailService

/** Adapts the Pigeon [FrameStoreApi] to the engine roles that make and clean frames. */
class FrameStoreBridge(
    private val frames: ThumbnailService,
    private val files: PrivateFiles,
) : FrameStoreApi {
    override suspend fun extractFrame(uri: String, sourceUs: Long): String =
        mapMediaErrors { frames.extractFrame(uri, sourceUs) }

    override suspend fun deleteUnusedFrames(usedUris: List<String>) = files.deleteUnusedFrames(usedUris)
}
