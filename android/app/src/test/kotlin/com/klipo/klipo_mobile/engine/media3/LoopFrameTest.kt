package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LoopFrameTest {
    @Test
    fun loopFrameIndex_followsTheTimeSinceTheOverlayStart() {
        // The cases of stickers_test.dart: 60 frames at 30 fps loop every 2 s.
        fun frame(elapsedUs: Long, frames: Double = 60.0, fps: Double = 30.0) = loopFrameIndex(elapsedUs, frames, fps)
        assertEquals(0, frame(0))
        assertEquals(15, frame(500_000))
        assertEquals(59, frame(1_999_999))
        assertEquals(0, frame(2_000_000))
        assertEquals(15, frame(2_500_000))
        assertEquals(45, frame(-500_000))
        assertEquals(59, frame(1_983_332, frames = 59.5))
        assertEquals(0, frame(1_983_333, frames = 59.5))
    }

    @Test
    fun parseLottiePiece_readsTheSizeAndAssetOfALottiePieceOnly() {
        val piece = parseLottiePiece("lottie:320x240:assets/stickers/noto/1f600.json")!!
        assertEquals(Triple(320, 240, "assets/stickers/noto/1f600.json"), Triple(piece.width, piece.height, piece.asset))
        assertNull(parseLottiePiece("/data/user/0/cache/overlay_1.png"))
        assertNull(parseLottiePiece("lottie:broken"))
    }
}
