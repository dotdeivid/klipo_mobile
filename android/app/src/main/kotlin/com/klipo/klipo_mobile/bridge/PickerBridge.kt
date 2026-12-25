package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.picker.VideoPicker

/** Adapts the Pigeon [VideoPickerApi] to the [VideoPicker]. */
class PickerBridge(private val picker: VideoPicker) : VideoPickerApi {
    override suspend fun pickVideo(): String? = picker.pick()

    override suspend fun pickVideos(): List<String> = picker.pickMany()
}
