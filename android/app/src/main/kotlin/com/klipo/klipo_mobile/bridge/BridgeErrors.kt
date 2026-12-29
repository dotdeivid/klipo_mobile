package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.EngineException

internal fun EngineException.toApiError() = EngineApiError(code.wireName, message)

internal fun EngineException.toMediaError() = MediaApiError(code.wireName, message)

/** Runs [block], reporting an [EngineException] to Dart as an [EngineApiError]. */
internal inline fun <T> mapErrors(block: () -> T): T =
    try {
        block()
    } catch (e: EngineException) {
        throw e.toApiError()
    }

/** Runs [block], reporting an [EngineException] to Dart as a [MediaApiError]. */
internal inline fun <T> mapMediaErrors(block: () -> T): T =
    try {
        block()
    } catch (e: EngineException) {
        throw e.toMediaError()
    }
