package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import io.flutter.FlutterInjector
import java.util.concurrent.ConcurrentHashMap

/**
 * The color filters of the app: N x N^2 LUT images bundled as Flutter assets
 * (see tool/build_filters.dart). Each image is decoded once and kept, since
 * the same filter is used by several clips, by the preview and by the export;
 * every fused color pass makes its own GL texture from the shared bitmap.
 */
internal class FilterLuts {
    private val bitmaps = ConcurrentHashMap<String, Bitmap>()

    /** Drops the decoded bitmaps (memory pressure); each is decoded again on its next use. */
    fun clear() = bitmaps.clear()

    /** The bitmap of the Flutter asset [asset], or null when it cannot be read. */
    fun bitmap(context: Context, asset: String): Bitmap? {
        bitmaps[asset]?.let { return it }
        return try {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
            val options = BitmapFactory.Options().apply {
                inScaled = false
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val decoded = context.applicationContext.assets.open(key).use {
                BitmapFactory.decodeStream(it, null, options)
            }
            decoded?.also { bitmaps.putIfAbsent(asset, it) }?.let { bitmaps.getValue(asset) }
        } catch (e: Exception) {
            Log.w(TAG, "Could not load the LUT $asset", e)
            null
        }
    }

    private companion object {
        const val TAG = "FilterLuts"
    }
}

/**
 * The GL texture of the filter LUT the fused color pass uses, made on the GL thread when the
 * asset changes and deleted by [clear]. A bitmap that is not an N x N^2 LUT counts as no filter.
 */
@OptIn(UnstableApi::class)
internal class LutTexture(private val context: Context, private val filterLuts: FilterLuts) {
    private var textureId = C.INDEX_UNSET
    private var loaded: String? = null

    /** Edge length N of the loaded LUT. */
    var length = 0
        private set

    /** The texture of [asset], loading it if it is not the one held. */
    fun textureFor(asset: String?): Int {
        if (asset == loaded && textureId != C.INDEX_UNSET) return textureId
        clear()
        val bitmap = asset?.let { filterLuts.bitmap(context, it) }?.takeIf { it.width * it.width == it.height }
            ?: identity
        textureId = GlUtil.createTexture(bitmap)
        length = bitmap.width
        loaded = asset
        return textureId
    }

    /** Frees the texture; does nothing when none is held (called on every frame without a filter). */
    fun clear() {
        if (textureId == C.INDEX_UNSET) return
        GlUtil.deleteTexture(textureId)
        textureId = C.INDEX_UNSET
        loaded = null
        length = 0
    }

    private companion object {
        const val IDENTITY_LENGTH = 25

        /** A LUT that changes nothing: each color maps to itself. */
        val identity: Bitmap by lazy {
            val n = IDENTITY_LENGTH
            val colors = IntArray(n * n * n)
            for (r in 0 until n) for (g in 0 until n) for (b in 0 until n) {
                val value = { c: Int -> c * 255 / (n - 1) }
                colors[b + n * (g + n * r)] =
                    (0xFF shl 24) or (value(r) shl 16) or (value(g) shl 8) or value(b)
            }
            Bitmap.createBitmap(colors, n, n * n, Bitmap.Config.ARGB_8888)
        }
    }
}
