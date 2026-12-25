package com.klipo.klipo_mobile.engine

/** Whether this failure, or any of its causes, is the disk running out of space (ENOSPC). */
internal fun Throwable.isOutOfSpace(): Boolean =
    generateSequence(this) { it.cause }.any { it.message?.contains("ENOSPC") == true }
