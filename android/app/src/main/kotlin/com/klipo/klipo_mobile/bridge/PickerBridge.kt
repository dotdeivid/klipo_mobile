package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.picker.MediaPicker

/** Adapts the Pigeon [VideoPickerApi] to the [MediaPicker]. */
class PickerBridge(private val picker: MediaPicker) : VideoPickerApi {
    override suspend fun pickMedia(): String? = picker.pick()

    override suspend fun pickManyMedia(): List<String> = picker.pickMany()

    override suspend fun pickVideoFile(): String? = picker.pickVideoFile()

    override suspend fun pickAudios(): List<String> = picker.pickAudios()

    override fun keepReadAccessOnly(uris: List<String>) = picker.keepReadAccessOnly(uris.toSet())
}
