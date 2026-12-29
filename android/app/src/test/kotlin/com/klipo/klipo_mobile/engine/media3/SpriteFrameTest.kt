package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.EngineLyricsScene
import com.klipo.klipo_mobile.engine.EngineLyricsShot
import com.klipo.klipo_mobile.engine.EngineLyricsSprite
import org.junit.Assert.assertEquals
import org.junit.Test

class LyricsFrameTest {
    @Test
    fun lyricsFrameAt_posesTheSpritesOfTheCurrentShot() {
        fun key(cy: Float, alpha: Float, hold: Boolean = false) =
            floatArrayOf(0.5f, cy, 1f, 1f, alpha, if (hold) 1f else 0f)
        // Moves from cy 0.2 to 0.6 while fading in, then jumps away and back.
        val moving = EngineLyricsSprite(
            piece = 0,
            clip = floatArrayOf(),
            keyTimes = longArrayOf(1_000_000, 2_000_000, 3_000_000),
            keys = key(0.2f, 0f) + key(0.6f, 1f) + key(0.9f, 1f, hold = true),
        )
        val blinking = EngineLyricsSprite(
            piece = 1,
            clip = floatArrayOf(),
            keyTimes = longArrayOf(1_000_000),
            keys = key(0.5f, 1f),
            blinkPeriodUs = 1_000_000,
            blinkOffUs = 150_000,
            blinkOriginUs = 1_000_000,
        )
        val scene = EngineLyricsScene(
            100, 100, listOf("a.png", "b.png"),
            listOf(EngineLyricsShot(1_000_000, 4_000_000, listOf(moving, blinking))),
        )
        fun pose(sprite: Int, cy: Float, alpha: Float) = LyricsSpritePose(0, sprite, 0.5f, cy, 1f, 1f, alpha)
        val cases = mapOf(
            500_000L to null,
            1_500_000L to listOf(pose(0, 0.4f, 0.5f), pose(1, 0.5f, 1f)),
            1_900_000L to listOf(pose(0, 0.56f, 0.9f)),
            2_500_000L to listOf(pose(0, 0.6f, 1f), pose(1, 0.5f, 1f)),
            3_000_000L to listOf(pose(0, 0.9f, 1f), pose(1, 0.5f, 1f)),
            4_000_000L to null,
        )
        cases.forEach { (time, expected) ->
            val actual = lyricsFrameAt(scene, time)?.map {
                it.copy(cy = Math.round(it.cy * 100) / 100f, alpha = Math.round(it.alpha * 100) / 100f)
            }
            assertEquals("at $time", expected, actual)
        }
    }
}
