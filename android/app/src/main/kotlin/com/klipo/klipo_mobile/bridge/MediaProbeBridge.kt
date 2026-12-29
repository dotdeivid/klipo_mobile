package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.MediaInspector

/** Adapts the Pigeon [MediaProbeApi] to the [MediaInspector]. */
class MediaProbeBridge(private val engine: MediaInspector) : MediaProbeApi {
    override suspend fun probe(uri: String): MediaInfoMessage =
        mapMediaErrors { engine.probe(uri) }.toMessage()

    override suspend fun probeAudio(uri: String): AudioSourceMessage =
        mapMediaErrors { engine.probeAudio(uri) }.toMessage()

    override suspend fun audioLevels(uri: String, stepUs: Long): ByteArray =
        mapMediaErrors { engine.audioLevels(uri, stepUs) }
}
