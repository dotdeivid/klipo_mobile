package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.EngineSpriteScene
import com.klipo.klipo_mobile.engine.EngineSpriteShot
import com.klipo.klipo_mobile.engine.EngineSprite
import com.klipo.klipo_mobile.engine.EngineSpriteKey
import org.junit.Assert.assertEquals
import org.junit.Test

class SpriteFrameTest {
    @Test
    fun spriteFrameAt_posesTheSpritesOfTheCurrentShot() {
        fun key(timeUs: Long, cy: Float, alpha: Float, jump: Boolean = false) =
            EngineSpriteKey(timeUs, 0.5f, cy, 1f, 1f, alpha, jump)
        // Moves from cy 0.2 to 0.6 while fading in, then jumps away and back.
        val moving = EngineSprite(
            piece = 0,
            clip = floatArrayOf(),
            keys = listOf(key(1_000_000, 0.2f, 0f), key(2_000_000, 0.6f, 1f), key(3_000_000, 0.9f, 1f, jump = true)),
        )
        val blinking = EngineSprite(
            piece = 1,
            clip = floatArrayOf(),
            keys = listOf(key(1_000_000, 0.5f, 1f)),
            blinkPeriodUs = 1_000_000,
            blinkOffUs = 150_000,
            blinkOriginUs = 1_000_000,
        )
        val scene = EngineSpriteScene(
            100, 100, listOf("a.png", "b.png"),
            listOf(EngineSpriteShot(1_000_000, 4_000_000, listOf(moving, blinking))),
        )
        // (sprite, cy, alpha) per visible sprite; null when no shot shows.
        val cases = mapOf<Long, List<Triple<Int, Float, Float>>?>(
            500_000L to null,
            1_500_000L to listOf(Triple(0, 0.4f, 0.5f), Triple(1, 0.5f, 1f)),
            1_900_000L to listOf(Triple(0, 0.56f, 0.9f)),
            2_500_000L to listOf(Triple(0, 0.6f, 1f), Triple(1, 0.5f, 1f)),
            3_000_000L to listOf(Triple(0, 0.9f, 1f), Triple(1, 0.5f, 1f)),
            4_000_000L to null,
        )
        val frame = SpriteFrame(SpriteFrame.capacityOf(scene))
        cases.forEach { (time, expected) ->
            frame.fill(scene, spriteShotAt(scene, time), time)
            val actual = if (frame.shot < 0) null else (0 until frame.count).map {
                assertEquals(0.5f, frame.cx(it), 0f)
                Triple(frame.spriteAt(it), Math.round(frame.cy(it) * 100) / 100f, Math.round(frame.alpha(it) * 100) / 100f)
            }
            assertEquals("at $time", expected, actual)
        }
        // Equal content compares equal; a moved sprite does not.
        val other = SpriteFrame(frame.count.coerceAtLeast(2))
        frame.fill(scene, 0, 1_500_000)
        other.fill(scene, 0, 1_500_000)
        assertEquals(true, frame.sameAs(other))
        other.fill(scene, 0, 1_600_000)
        assertEquals(false, frame.sameAs(other))
    }

    @Test
    fun batchLifetime_recyclesOnceAfterCloseAndTheLastUser() {
        var recycled = 0
        val lifetime = BatchLifetime { recycled++ }
        lifetime.acquire()
        lifetime.letGo()
        assertEquals("a job ended but the batch goes on", 0, recycled)
        lifetime.acquire()
        lifetime.close()
        assertEquals("closed but a job still holds it", 0, recycled)
        lifetime.letGo()
        lifetime.close()
        assertEquals(1, recycled)
    }
}
