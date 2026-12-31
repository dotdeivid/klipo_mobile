package com.klipo.klipo_mobile.speech

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

/**
 * Turns mono audio at [inputRate] into [outputRate], buffer after buffer: each output sample keeps its exact place on
 * the input's time line, so the result does not drift however long the file is.
 *
 * Going down, a low-pass filter runs first: plain interpolation folds what lies above the new rate's limit (cymbals,
 * guitars) back onto the voice band, and on a loud chorus that noise made the recognizer lose the last minute of a
 * song. Then linear interpolation picks the output samples.
 */
internal class MonoResampler(private val inputRate: Int, private val outputRate: Int = SPEECH_RATE) {
    private val step = inputRate.toDouble() / outputRate
    private val taps = if (inputRate > outputRate) lowPass(0.9 * outputRate / 2 / inputRate) else null

    // The filter is causal: its output at index n is the input centered at n - delay. Sampling [delay] later keeps
    // every output on its own input time.
    private val delay = taps?.let { (it.size - 1) / 2 } ?: 0
    private val history = FloatArray((taps?.size ?: 1) - 1) // the last inputs, for the filter to continue

    private var base = 0L // index of the first sample of the next buffer, in the filtered stream
    private var previous = 0f // the filtered sample just before [base]
    private var produced = 0L // output samples so far

    /** The output samples that the first [count] samples of [mono] complete. */
    fun push(mono: FloatArray, count: Int = mono.size): FloatArray {
        if (count == 0) return FloatArray(0)
        val input = taps?.let { filter(mono, count, it) } ?: mono
        val last = base + count - 1
        val out = FloatArray(((last - delay - produced * step) / step).toInt().coerceAtLeast(0) + 2)
        var n = 0
        while (true) {
            val x = produced * step + delay
            val i = floor(x).toLong()
            if (i + 1 > last) break
            val frac = (x - i).toFloat()
            val s0 = if (i < base) previous else input[(i - base).toInt()]
            val s1 = input[(i + 1 - base).toInt()]
            out[n++] = s0 + (s1 - s0) * frac
            produced++
        }
        previous = input[count - 1]
        base += count
        return if (n == out.size) out else out.copyOf(n)
    }

    // Convolves the first [count] samples of [mono] with [taps], continuing from the inputs of the last buffer.
    private fun filter(mono: FloatArray, count: Int, taps: FloatArray): FloatArray {
        val keep = history.size
        val joined = FloatArray(keep + count)
        history.copyInto(joined)
        mono.copyInto(joined, keep, 0, count)
        val out = FloatArray(count)
        for (n in 0 until count) {
            var sum = 0f
            val end = n + keep // joined index of input n
            for (k in taps.indices) sum += taps[k] * joined[end - k]
            out[n] = sum
        }
        joined.copyInto(history, 0, count, keep + count)
        return out
    }

    private companion object {
        const val TAPS = 63

        // A windowed-sinc low-pass (Blackman) passing up to [cutoff] of the input rate, with unit gain.
        fun lowPass(cutoff: Double): FloatArray {
            val middle = (TAPS - 1) / 2.0
            val taps = DoubleArray(TAPS) { k ->
                val t = k - middle
                val sinc = if (t == 0.0) 2 * cutoff else sin(2 * PI * cutoff * t) / (PI * t)
                val window = 0.42 - 0.5 * cos(2 * PI * k / (TAPS - 1)) + 0.08 * cos(4 * PI * k / (TAPS - 1))
                sinc * window
            }
            val sum = taps.sum()
            return FloatArray(TAPS) { (taps[it] / sum).toFloat() }
        }
    }
}

/** The sample rate the recognizer reads. */
internal const val SPEECH_RATE = 16_000
