package com.klipo.klipo_mobile.speech

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import kotlin.math.floor

class MonoResamplerTest {
    // Feeds a ramp (sample i = i) in buffers of [chunk] and returns everything produced.
    private fun resampleRamp(rate: Int, total: Int, chunk: Int): FloatArray {
        val resampler = MonoResampler(rate)
        val out = ArrayList<Float>()
        var start = 0
        while (start < total) {
            val count = minOf(chunk, total - start)
            out += resampler.push(FloatArray(count) { (start + it).toFloat() }).toList()
            start += count
        }
        return out.toFloatArray()
    }

    @Test
    fun resamplesToSpeechRateWithoutDrift() {
        // rate to 16 kHz: output sample k sits at input time k * rate / 16000, whatever the buffer sizes.
        for ((rate, chunk) in listOf(16_000 to 512, 44_100 to 1_024, 48_000 to 777, 8_000 to 100)) {
            val total = rate * 3
            val step = rate / 16_000.0
            val out = resampleRamp(rate, total, chunk)
            val expected = FloatArray(out.size) { (it * step).toFloat() }
            assertArrayEquals("rate $rate", expected, out, 0.01f)
            // Every output that has an input sample after it is produced, and no other.
            val last = total - 1
            assertEquals("rate $rate", true, floor((out.size - 1) * step) + 1 <= last)
            assertEquals("rate $rate", true, floor(out.size * step) + 1 > last)
            // Buffer sizes change nothing.
            assertArrayEquals("rate $rate", out, resampleRamp(rate, total, total), 0f)
        }
    }
}
