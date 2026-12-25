package com.klipo.klipo_mobile.engine.media3

/** Rounds to the nearest even number of pixels, as video encoders require. */
internal fun evenPixels(value: Double): Int = (Math.round(value / 2) * 2).toInt()
