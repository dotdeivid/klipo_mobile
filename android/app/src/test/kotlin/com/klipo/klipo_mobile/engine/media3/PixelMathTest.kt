package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Test

class PixelMathTest {
    @Test
    fun evenPixels_roundsToNearestEvenNumber() {
        listOf(0.0 to 0, 1.0 to 2, 1079.0 to 1080, 1080.0 to 1080, 719.4 to 720, 721.0 to 722, 1920.9 to 1920)
            .forEach { (input, expected) -> assertEquals("$input", expected, evenPixels(input)) }
    }
}
