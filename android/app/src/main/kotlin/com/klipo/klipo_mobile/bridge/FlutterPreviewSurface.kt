package com.klipo.klipo_mobile.bridge

import android.view.Surface
import com.klipo.klipo_mobile.engine.PreviewSurface
import io.flutter.view.TextureRegistry

/** [PreviewSurface] backed by a Flutter [TextureRegistry.SurfaceProducer]. */
class FlutterPreviewSurface(
    private val producer: TextureRegistry.SurfaceProducer,
) : PreviewSurface {

    override val handlesRotation: Boolean
        get() = producer.handlesCropAndRotation()

    override fun current(): Surface = producer.surface

    override fun setBufferSize(width: Int, height: Int) {
        if (producer.width != width || producer.height != height) producer.setSize(width, height)
    }

    override fun setLifecycleCallback(callback: PreviewSurface.Callback?) {
        producer.setCallback(
            callback?.let {
                object : TextureRegistry.SurfaceProducer.Callback {
                    override fun onSurfaceAvailable() = it.onSurfaceAvailable()

                    override fun onSurfaceCleanup() = it.onSurfaceCleanup()
                }
            },
        )
    }
}
