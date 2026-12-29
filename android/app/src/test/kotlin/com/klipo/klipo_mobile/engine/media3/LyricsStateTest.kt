package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.EngineLyricsLine
import com.klipo.klipo_mobile.engine.EngineLyricsUnit
import org.junit.Assert.assertEquals
import org.junit.Test

class LyricsStateTest {
    @Test
    fun lyricsStateAt_showsTheCurrentLineWithEachUnitFadingIn() {
        val rect = floatArrayOf(0f, 0f, 1f, 1f)
        val lines = listOf(
            EngineLyricsLine(
                "a.png", 1_000_000, 2_000_000,
                listOf(EngineLyricsUnit(1_000_000, 100_000, rect), EngineLyricsUnit(1_100_000, 0, rect)),
            ),
            // A gap before the next line: nothing shows in it.
            EngineLyricsLine("b.png", 3_000_000, 4_000_000, listOf(EngineLyricsUnit(3_000_000, 150_000, rect))),
        )
        val cases = mapOf(
            500_000L to null,
            1_050_000L to LyricsState(0, listOf(0.5f, 0f)),
            1_100_000L to LyricsState(0, listOf(1f, 1f)),
            2_500_000L to null,
            3_075_000L to LyricsState(1, listOf(0.5f)),
            4_000_000L to null,
        )
        cases.forEach { (time, expected) -> assertEquals("at $time", expected, lyricsStateAt(lines, time)) }
    }
}
