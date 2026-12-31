package com.klipo.klipo_mobile.speech

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt

class MonoResamplerTest {
    // Feeds [total] samples of [signal] in buffers of [chunk] and returns everything produced.
    private fun resample(rate: Int, total: Int, chunk: Int, signal: (Int) -> Float): FloatArray {
        val resampler = MonoResampler(rate)
        val out = ArrayList<Float>()
        var start = 0
        while (start < total) {
            val count = minOf(chunk, total - start)
            out += resampler.push(FloatArray(count) { signal(start + it) }).toList()
            start += count
        }
        return out.toFloatArray()
    }

    @Test
    fun resamplesToSpeechRateWithoutDriftOrFoldedNoise() {
        // A ramp (sample i = i / rate) stays a ramp through the filter: output k sits at input time k / 16000,
        // whatever the buffer sizes. The first few outputs come out of the filter's silent start.
        for ((rate, chunk) in listOf(16_000 to 512, 44_100 to 1_024, 48_000 to 777, 8_000 to 100)) {
            val total = rate * 3
            val ramp = { i: Int -> i.toFloat() / rate }
            val out = resample(rate, total, chunk, ramp)
            for (k in 20 until out.size) {
                assertEquals("rate $rate, sample $k", k / 16_000f, out[k], 1e-4f)
            }
            // Only the filter's delay (under 1 ms) is left out at the end.
            assertEquals("rate $rate: length", 3 * 16_000f, out.size.toFloat(), 16f)
            assertArrayEquals("rate $rate: buffers", out, resample(rate, total, total, ramp), 0f)
        }

        // Going down, a tone above the new limit (8 kHz) is filtered out instead of folding onto the voice band;
        // one in the voice band passes.
        fun rms(frequency: Double): Double {
            val out = resample(44_100, 44_100, 1_024) { i -> sin(2 * PI * frequency * i / 44_100).toFloat() }
            val tail = out.drop(100)
            return sqrt(tail.sumOf { it.toDouble() * it } / tail.size)
        }
        assertTrue("12 kHz is removed", rms(12_000.0) < 0.05)
        assertEquals("1 kHz passes", sqrt(0.5), rms(1_000.0), 0.05)
    }
}
