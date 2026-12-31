package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Canvas
import com.airbnb.lottie.LottieComposition
import com.airbnb.lottie.LottieCompositionFactory
import com.airbnb.lottie.LottieDrawable
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import io.flutter.FlutterInjector
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * A scene piece that is an animated Lottie asset instead of a PNG file. The Dart side names it
 * `lottie:<width>x<height>:<asset path>` (`lottiePieceRef`, lottie_piece.dart): the size is the piece's natural size in
 * pixels, the path a Flutter asset. A split or start-trimmed sticker adds `@<offsetUs>` after the path: the loop phase
 * its animation already has when the piece starts.
 */
internal class LottiePieceRef(val width: Int, val height: Int, val asset: String, val offsetUs: Long = 0)

/** The Lottie piece [piece] names; null for any other piece (a PNG path). */
internal fun parseLottiePiece(piece: String): LottiePieceRef? {
    if (!piece.startsWith("lottie:")) return null
    val rest = piece.removePrefix("lottie:")
    val split = rest.indexOf(':')
    if (split < 0) return null
    val size = rest.substring(0, split).split('x')
    val width = size.getOrNull(0)?.toIntOrNull() ?: return null
    val height = size.getOrNull(1)?.toIntOrNull() ?: return null
    val target = rest.substring(split + 1)
    val at = target.lastIndexOf('@')
    val offsetUs = if (at >= 0) target.substring(at + 1).toLongOrNull() else null
    return if (offsetUs == null) LottiePieceRef(width, height, target)
    else LottiePieceRef(width, height, target.substring(0, at), offsetUs)
}

/**
 * The frame of a looping animation [elapsedUs] after its overlay starts, following the rules of the Dart
 * `loop_frame.dart` (pinned by LoopFrameTest.kt): the loop lasts round(frames / frameRate * 1e6) and its phase is
 * [elapsedUs] modulo that; the frame is floor(phase * frameRate / 1e6), at most the last one.
 */
internal fun loopFrameIndex(elapsedUs: Long, frames: Double, frameRate: Double): Int {
    val durationUs = max(Math.round(frames / frameRate * 1_000_000), 1L)
    val phase = Math.floorMod(elapsedUs, durationUs)
    val last = max(ceil(frames).toInt() - 1, 0)
    return min(floor(phase * frameRate / 1_000_000).toInt(), last)
}

/** One decoded Lottie animation, drawn at a chosen frame into a canvas at its natural size. */
internal class LottiePiece(val ref: LottiePieceRef, composition: LottieComposition) {
    private val frames = (composition.endFrame - composition.startFrame).toDouble()
    private val frameRate = composition.frameRate.toDouble()
    private val drawable = LottieDrawable().apply {
        setComposition(composition)
        setBounds(0, 0, ref.width, ref.height)
    }

    /** The frame shown [elapsedUs] after the animation starts, looping, from the piece's own phase offset. */
    fun frameAt(elapsedUs: Long) = loopFrameIndex(elapsedUs + ref.offsetUs, frames, frameRate)

    /** Draws [frame] over the canvas's origin, [ref] pixels wide and tall, with [alpha] (0 to 255). */
    fun draw(canvas: Canvas, frame: Int, alpha: Int) {
        drawable.progress = frame / frames.toFloat()
        drawable.alpha = alpha
        drawable.draw(canvas)
    }

    companion object {
        /** Reads the Flutter asset [ref] names. */
        fun load(context: Context, ref: LottiePieceRef): LottiePiece {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(ref.asset)
            // A sticker missing from this build fails like any unreadable one.
            val result = try {
                context.assets.open(key).use { LottieCompositionFactory.fromJsonInputStreamSync(it, key) }
            } catch (e: java.io.IOException) {
                throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the sticker ${ref.asset}", e)
            }
            val composition = result.value
                ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the sticker ${ref.asset}")
            return LottiePiece(ref, composition)
        }
    }
}
