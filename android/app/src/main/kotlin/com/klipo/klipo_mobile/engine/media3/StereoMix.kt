package com.klipo.klipo_mobile.engine.media3

import androidx.annotation.OptIn
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.util.UnstableApi

/**
 * Makes any sound stereo: mono goes to both sides, stereo stays, and
 * surround (3 to [MAX_CHANNELS] channels, e.g. 5.1, or 7.1.4 from Dolby
 * Atmos music) is mixed down. Media3 only converts mono and stereo on its
 * own, so mixing a surround source fails without this; and the mix takes
 * the format of its first input, so a mono video would flatten stereo music.
 *
 * Centre and surround channels go to both sides at -3 dB and the LFE
 * channel is dropped, as in the usual ITU downmix. Channels past 7.1
 * (height channels) go in pairs to the left and right surround.
 */
@OptIn(UnstableApi::class)
internal fun stereoMix(): ChannelMixingAudioProcessor = ChannelMixingAudioProcessor().apply {
    putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(1, 2))
    putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(2, 2))
    for (channelCount in 3..MAX_CHANNELS) {
        val coefficients = stereoCoefficients(channelCount)
        putChannelMixingMatrix(ChannelMixingMatrix(channelCount, 2, coefficients))
    }
}

/** Row-major (input channel, left/right) mix coefficients for [channelCount] channels. */
internal fun stereoCoefficients(channelCount: Int): FloatArray {
    val coefficients = FloatArray(channelCount * 2)
    layoutOf(channelCount).forEachIndexed { input, side ->
        val (left, right) = when (side) {
            Side.LEFT -> 1f to 0f
            Side.RIGHT -> 0f to 1f
            Side.BOTH -> HALF_POWER to HALF_POWER
            Side.LEFT_SURROUND -> HALF_POWER to 0f
            Side.RIGHT_SURROUND -> 0f to HALF_POWER
            Side.NONE -> 0f to 0f
        }
        coefficients[input * 2] = left
        coefficients[input * 2 + 1] = right
    }
    return coefficients
}

private enum class Side { LEFT, RIGHT, BOTH, LEFT_SURROUND, RIGHT_SURROUND, NONE }

private const val HALF_POWER = 0.7071f

private const val MAX_CHANNELS = 24

private fun layoutOf(channelCount: Int): List<Side> = LAYOUTS[channelCount]
    ?: (LAYOUTS.getValue(8) + (8 until channelCount).map { index ->
        when {
            // An unpaired last channel goes to both sides.
            index == channelCount - 1 && (index - 8) % 2 == 0 -> Side.BOTH
            (index - 8) % 2 == 0 -> Side.LEFT_SURROUND
            else -> Side.RIGHT_SURROUND
        }
    })

/** Channel order of Android's standard layouts, by channel count. */
private val LAYOUTS = mapOf(
    // L R C
    3 to listOf(Side.LEFT, Side.RIGHT, Side.BOTH),
    // L R Ls Rs
    4 to listOf(Side.LEFT, Side.RIGHT, Side.LEFT_SURROUND, Side.RIGHT_SURROUND),
    // L R C Ls Rs
    5 to listOf(Side.LEFT, Side.RIGHT, Side.BOTH, Side.LEFT_SURROUND, Side.RIGHT_SURROUND),
    // L R C LFE Ls Rs
    6 to listOf(Side.LEFT, Side.RIGHT, Side.BOTH, Side.NONE, Side.LEFT_SURROUND, Side.RIGHT_SURROUND),
    // L R C LFE Cs Ls Rs
    7 to listOf(
        Side.LEFT, Side.RIGHT, Side.BOTH, Side.NONE, Side.BOTH, Side.LEFT_SURROUND, Side.RIGHT_SURROUND,
    ),
    // L R C LFE Ls Rs Lb Rb
    8 to listOf(
        Side.LEFT, Side.RIGHT, Side.BOTH, Side.NONE,
        Side.LEFT_SURROUND, Side.RIGHT_SURROUND, Side.LEFT_SURROUND, Side.RIGHT_SURROUND,
    ),
)
