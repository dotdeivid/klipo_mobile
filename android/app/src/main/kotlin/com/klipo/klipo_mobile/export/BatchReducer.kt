package com.klipo.klipo_mobile.export

import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportWarning

/** Something that happened to the output being exported. */
internal sealed interface BatchEvent {
    data class Saved(val uri: String, val warnings: List<ExportWarning>) : BatchEvent

    /** The current output failed or was cancelled. */
    data class Failed(val error: EngineException) : BatchEvent

    /** Cancel or timeout from outside: stops the current output (if any) and skips the rest of the batch. */
    data class Abort(val error: EngineException) : BatchEvent
}

/**
 * What an event did: the [state] after it, how many outputs after the current one were skipped with [error]
 * (the UI is told once per skipped output), and whether the batch is over so the session must be freed.
 */
internal data class BatchStep(
    val state: ExportSessionState,
    val accepted: Boolean,
    val skipped: Int = 0,
    val endsBatch: Boolean = false,
    /** False when only skipped outputs are reported (an abort between two outputs: the current one already ended). */
    val reportsOwn: Boolean = true,
)

/** The rules that turn the events of a batch into outcomes. Pure, so they are tested without a service. */
internal object BatchReducer {
    fun reduce(state: ExportSessionState, event: BatchEvent): BatchStep {
        if (!state.running) return BatchStep(state, accepted = false)
        return when (event) {
            is BatchEvent.Saved -> {
                if (state.targetEnded) return BatchStep(state, accepted = false)
                BatchStep(
                    state.recording(state.index, TargetOutcome.Saved(event.uri, event.warnings)),
                    accepted = true,
                    endsBatch = state.index == state.total - 1,
                )
            }
            is BatchEvent.Failed -> fail(state, event.error)
            is BatchEvent.Abort -> {
                val aborted = state.copy(aborted = true)
                when {
                    !state.targetEnded -> fail(aborted, event.error)
                    // Between two outputs: the next one is still awaited by Dart.
                    state.index < state.total - 1 -> {
                        val skipped = if (event.error.code == EngineErrorCode.CANCELLED) 1 else state.total - 1 - state.index
                        BatchStep(aborted.skipping(skipped, event.error), accepted = true, skipped = skipped, endsBatch = true, reportsOwn = false)
                    }
                    else -> BatchStep(aborted, accepted = false)
                }
            }
        }
    }

    private fun fail(state: ExportSessionState, error: EngineException): BatchStep {
        if (state.targetEnded) return BatchStep(state, accepted = false)
        val cancelled = error.code == EngineErrorCode.CANCELLED
        val aborted = state.aborted || cancelled
        // A timeout skips the rest of the batch: each skipped output is reported.
        val skipped = if (aborted && !cancelled) state.total - 1 - state.index else 0
        val next = state.copy(aborted = aborted).recording(state.index, TargetOutcome.Failed(error)).skipping(skipped, error)
        return BatchStep(next, accepted = true, skipped = skipped, endsBatch = aborted || state.index == state.total - 1)
    }

    /** Records [count] outputs after the current one as failed with [error]. */
    private fun ExportSessionState.skipping(count: Int, error: EngineException): ExportSessionState =
        (index + 1..index + count).fold(this) { s, i -> s.recording(i, TargetOutcome.Failed(error)) }

    /** The first outcome of an index stands. */
    private fun ExportSessionState.recording(index: Int, outcome: TargetOutcome): ExportSessionState =
        if (index in outcomes) this else copy(outcomes = outcomes + (index to outcome))
}
