package com.klipo.klipo_mobile.export

import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportWarning
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update

/** How one output of a batch ended. */
sealed interface TargetOutcome {
    /** Published in the gallery at [uri]. */
    data class Saved(val uri: String, val warnings: List<ExportWarning>) : TargetOutcome

    /** Failed, was cancelled or was skipped because of [error]. */
    data class Failed(val error: EngineException) : TargetOutcome
}

/**
 * What the export session knows at one moment: the [request] being exported (null when idle), the
 * position and progress of the output being exported, and how each finished output ended, by index.
 */
data class ExportSessionState(
    val request: ExportRequest? = null,
    val index: Int = 0,
    val percent: Int = 0,
    val outcomes: Map<Int, TargetOutcome> = emptyMap(),
    /** Set when the rest of the batch must be skipped (cancelled or timed out). */
    val aborted: Boolean = false,
    /** Whether every output of the session is audio-only; kept after [ExportSessionStore.finish] clears [request]. */
    val audioOnly: Boolean = false,
) {
    val running: Boolean get() = request != null

    val total: Int get() = request?.targets?.size ?: 0

    /** Whether the output at [index] already ended. */
    val targetEnded: Boolean get() = index in outcomes

    val savedCount: Int get() = outcomes.values.count { it is TargetOutcome.Saved }

    /** Outputs that failed; a cancellation is not a failure. */
    val failedCount: Int
        get() = outcomes.values.count { it is TargetOutcome.Failed && it.error.code != EngineErrorCode.CANCELLED }
}

/**
 * Holds the state of the export session (the single source of the batch state), safe to update from any thread. The UI reads [state] when it
 * (re)attaches, so it learns the real outcome of every output that ended while it was away.
 */
class ExportSessionStore {
    private val flow = MutableStateFlow(ExportSessionState())

    val state: StateFlow<ExportSessionState> get() = flow

    /** Begins a session; false when one is already running. */
    fun tryStart(request: ExportRequest): Boolean {
        var started = false
        flow.update { current ->
            started = !current.running
            if (started) ExportSessionState(request = request, audioOnly = request.targets.isNotEmpty() && request.targets.all { it.audioOnly }) else current
        }
        return started
    }

    /** The output at [index] starts, at 0 %. */
    fun beginTarget(index: Int) = flow.update { if (it.running) it.copy(index = index, percent = 0) else it }

    fun setPercent(percent: Int) = flow.update { if (it.running) it.copy(percent = percent) else it }

    /** Records how the output at [index] ended; the first outcome of an index stands. */
    fun record(index: Int, outcome: TargetOutcome) =
        flow.update { if (index in it.outcomes) it else it.copy(outcomes = it.outcomes + (index to outcome)) }

    /** Applies [event] with the [BatchReducer] rules; the step tells what the caller must report. */
    internal fun apply(event: BatchEvent): BatchStep {
        var step = BatchStep(flow.value, accepted = false)
        flow.update { current ->
            step = BatchReducer.reduce(current, event)
            step.state
        }
        return step
    }

    /** Ends the session; the outcomes stay until the next one starts. */
    fun finish() = flow.update { it.copy(request = null) }
}
