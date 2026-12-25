package com.klipo.klipo_mobile.engine.media3

import androidx.media3.common.util.Size
import com.klipo.klipo_mobile.engine.PreviewListener
import com.klipo.klipo_mobile.engine.VideoGeometry

/** Canvas size of the preview and the geometry reported to the UI, without repeats. */
internal class PreviewGeometry(
    private val listener: PreviewListener,
    private val isReleased: () -> Boolean,
) {
    private var last: VideoGeometry? = null

    fun emit(geometry: VideoGeometry) {
        if (isReleased() || geometry == last) return
        last = geometry
        listener.onVideoGeometry(geometry)
    }

    companion object {
        /** Long side of the preview frame: sharp enough, light on the GPU. */
        private const val PREVIEW_LONG_SIDE = 1280

        fun canvasSize(aspectRatio: Double): Size {
            val ratio = if (aspectRatio > 0) aspectRatio else 16.0 / 9
            return if (ratio >= 1) {
                Size(PREVIEW_LONG_SIDE, evenPixels(PREVIEW_LONG_SIDE / ratio))
            } else {
                Size(evenPixels(PREVIEW_LONG_SIDE * ratio), PREVIEW_LONG_SIDE)
            }
        }

        /** The composition's texture already has the canvas shape and orientation. */
        fun canvasGeometry(size: Size) = VideoGeometry(
            width = size.width,
            height = size.height,
            rotationCorrectionDegrees = 0,
            pixelAspectRatio = 1f,
        )
    }
}
