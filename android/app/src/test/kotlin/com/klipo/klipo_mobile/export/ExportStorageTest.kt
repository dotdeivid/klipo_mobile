package com.klipo.klipo_mobile.export

import org.junit.Assert.assertEquals
import org.junit.Test

class ExportStorageTest {
    private val margin = 64.0 * 1024 * 1024
    private val audioPerUs = 256_000.0 / 8 / 1_000_000

    @Test
    fun neededBytes_scalesVideoAddsSoundAndCopies() {
        // videoBytes, soundUs, pixelRatio, copies -> expected
        data class Case(val video: Double, val soundUs: Long, val ratio: Double, val copies: Int, val expected: Double, val quality: Double = 1.0)
        listOf(
            Case(1000.0, 0, 1.0, 1, 1000 * 1.2 + margin),
            Case(1000.0, 0, 0.5, 1, 500 * 1.2 + margin), // reduced output scales the video
            Case(1000.0, 0, 3.0, 1, 1000 * 1.2 + margin), // ratio above 1 is clamped
            Case(1000.0, 0, -1.0, 1, margin), // negative ratio clamps to 0
            Case(1000.0, 0, 0.0, 1, margin), // an audio-only output (ratio 0) reserves no video
            Case(1000.0, 2_000_000, 1.0, 1, (1000 + audioPerUs * 2_000_000) * 1.2 + margin),
            Case(1000.0, 0, 1.0, 2, 1000 * 1.2 * 2 + margin), // temp copy doubles it
            Case(1000.0, 0, 0.5, 1, 750 * 1.2 + margin, 1.5), // high quality scales the video up
            Case(5e12, 0, 1.0, 1, 5e12 * 1.2 + margin), // beyond Int/Long-overflow territory stays exact in double
        ).forEach {
            assertEquals(it.toString(), it.expected, ExportStorage.neededBytes(it.video, it.soundUs, it.ratio, it.copies, it.quality), 1e-3)
        }
    }
}
