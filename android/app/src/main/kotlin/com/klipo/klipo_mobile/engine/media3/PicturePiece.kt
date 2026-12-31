package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import kotlin.math.max

/**
 * A scene piece that is a picture decoded here instead of a PNG file drawn by Dart. The Dart side names it
 * `picture:<width>x<height>:<uri>` (`picturePieceRef`, core_overlay_exporters.dart): the size is the piece's size in
 * pixels, the URI the picture the overlay shows. Decoding it natively keeps the photo's own quality.
 */
internal class PicturePieceRef(val width: Int, val height: Int, val uri: String)

/** The picture piece [piece] names; null for any other piece. */
internal fun parsePicturePiece(piece: String): PicturePieceRef? {
    if (!piece.startsWith("picture:")) return null
    val rest = piece.removePrefix("picture:")
    val split = rest.indexOf(':')
    if (split < 0) return null
    val size = rest.substring(0, split).split('x')
    val width = size.getOrNull(0)?.toIntOrNull()?.takeIf { it > 0 } ?: return null
    val height = size.getOrNull(1)?.toIntOrNull()?.takeIf { it > 0 } ?: return null
    return PicturePieceRef(width, height, rest.substring(split + 1))
}

/**
 * The picture [ref] names, upright and as [PicturePieceRef.width] x [PicturePieceRef.height] pixels: the largest
 * centered part with those proportions, scaled to fit (as the PNG of `renderPicturePng` was).
 */
internal fun decodePicturePiece(context: Context, ref: PicturePieceRef): Bitmap {
    // Decoded large enough for the crop: a tall piece of a wide photo keeps its detail.
    val source = Pictures.decodeCovering(context, ref.uri, ref.width, ref.height)
    try {
        val box = Bitmap.createBitmap(ref.width, ref.height, Bitmap.Config.ARGB_8888)
        val wide = source.width.toLong() * ref.height > source.height.toLong() * ref.width
        val cropWidth = if (wide) (source.height.toLong() * ref.width / ref.height).toInt() else source.width
        val cropHeight = if (wide) source.height else (source.width.toLong() * ref.height / ref.width).toInt()
        val left = (source.width - cropWidth) / 2
        val top = (source.height - cropHeight) / 2
        val crop = Rect(left, top, left + max(cropWidth, 1), top + max(cropHeight, 1))
        Canvas(box).drawBitmap(source, crop, Rect(0, 0, ref.width, ref.height), Paint(Paint.FILTER_BITMAP_FLAG))
        return box
    } finally {
        source.recycle()
    }
}
