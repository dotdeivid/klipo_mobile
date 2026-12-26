package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.ColorLut
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.RgbMatrix
import androidx.media3.effect.SingleColorLut
import com.klipo.klipo_mobile.engine.EngineClip
import io.flutter.FlutterInjector
import java.util.concurrent.ConcurrentHashMap

/**
 * The color filters of the app: N x N^2 LUT images bundled as Flutter assets
 * (see tool/build_filters.dart). Each image is decoded once and kept, since
 * the same filter is used by several clips, by the preview and by the export;
 * every effect gets its own [SingleColorLut] over the shared bitmap, whose
 * GL texture the pipeline releases with the effect.
 */
internal object FilterLuts {
    private const val TAG = "FilterLuts"
    private val bitmaps = ConcurrentHashMap<String, Bitmap>()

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
}

/** The video effect for the color filter of [this] clip; null without one or when its LUT cannot be read. */
@OptIn(UnstableApi::class)
internal fun EngineClip.lutEffect(context: Context): Effect? {
    val bitmap = FilterLuts.bitmap(context, lutAsset ?: return null) ?: return null
    return try {
        SingleColorLut.createFromBitmap(bitmap)
    } catch (e: IllegalArgumentException) {
        Log.w("FilterLuts", "Invalid LUT $lutAsset", e)
        null
    }
}

/**
 * A color filter that can change while the player runs: every frame it
 * draws the LUT that [asset] names at that moment (null for none), so
 * choosing another filter needs no new composition. Textures are made on the
 * GL thread when the choice changes. HDR frames, which LUTs do not support,
 * pass through untouched.
 */
@OptIn(UnstableApi::class)
internal class LiveColorLut(
    private val context: Context,
    private val asset: () -> String?,
) : ColorLut {
    private var textureId = C.INDEX_UNSET
    private var length = IDENTITY_LENGTH
    /** The asset the texture holds; "" for the identity. */
    private var loaded: String? = null

    override fun getLutTextureId(presentationTimeUs: Long): Int {
        val wanted = asset() ?: ""
        if (wanted != loaded || textureId == C.INDEX_UNSET) {
            val bitmap = if (wanted.isEmpty()) identity else FilterLuts.bitmap(context, wanted) ?: identity
            if (textureId != C.INDEX_UNSET) GlUtil.deleteTexture(textureId)
            textureId = GlUtil.createTexture(bitmap)
            length = bitmap.width
            loaded = wanted
        }
        return textureId
    }

    override fun getLength(presentationTimeUs: Long): Int = length

    override fun release() {
        if (textureId != C.INDEX_UNSET) GlUtil.deleteTexture(textureId)
        textureId = C.INDEX_UNSET
        loaded = null
    }

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        if (useHdr) {
            RgbMatrix { _, _ -> GlUtil.create4x4IdentityMatrix() }.toGlShaderProgram(context, true)
        } else {
            super.toGlShaderProgram(context, false)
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
