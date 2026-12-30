package com.klipo.klipo_mobile.speech

import kotlin.math.floor

/**
 * Turns mono audio at [inputRate] into [outputRate] by linear interpolation, buffer after buffer: each output sample
 * keeps its exact place on the input's time line, so the result does not drift however long the file is.
 */
internal class MonoResampler(private val inputRate: Int, private val outputRate: Int = SPEECH_RATE) {
    private val step = inputRate.toDouble() / outputRate
    private var base = 0L // input index of the first sample of the next buffer
    private var previous = 0f // the input sample just before [base]
    private var produced = 0L // output samples so far

    /** The output samples that the first [count] samples of [mono] complete. */
    fun push(mono: FloatArray, count: Int = mono.size): FloatArray {
        if (count == 0) return FloatArray(0)
        val last = base + count - 1
        val out = FloatArray(((last - produced * step) / step).toInt().coerceAtLeast(0) + 2)
        var n = 0
        while (true) {
            val x = produced * step
            val i = floor(x).toLong()
            if (i + 1 > last) break
            val frac = (x - i).toFloat()
            val s0 = if (i < base) previous else mono[(i - base).toInt()]
            val s1 = mono[(i + 1 - base).toInt()]
            out[n++] = s0 + (s1 - s0) * frac
            produced++
        }
        previous = mono[count - 1]
        base += count
        return if (n == out.size) out else out.copyOf(n)
    }
}

/** The sample rate the recognizer reads. */
internal const val SPEECH_RATE = 16_000
