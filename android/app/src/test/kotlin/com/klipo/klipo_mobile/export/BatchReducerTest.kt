package com.klipo.klipo_mobile.export

import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class BatchReducerTest {
    private val request = ExportRequest(emptyList(), emptyList(), targets = List(3) { ExportTarget() })
    private val cancelled = EngineException(EngineErrorCode.CANCELLED, "cancelled")
    private val timeout = EngineException(EngineErrorCode.EXPORT_FAILED, "timeout")
    private val saved = BatchEvent.Saved("content://a", emptyList())

    private fun at(index: Int, vararg outcomes: Pair<Int, TargetOutcome>, aborted: Boolean = false) =
        ExportSessionState(request = request, index = index, outcomes = mapOf(*outcomes), aborted = aborted)

    private val savedOutcome = TargetOutcome.Saved("content://a", emptyList())

    @Test
    fun reduce_turnsBatchEventsIntoOutcomes() {
        data class Case(
            val name: String,
            val state: ExportSessionState,
            val event: BatchEvent,
            val outcomes: Map<Int, TargetOutcome>,
            val skipped: Int,
            val endsBatch: Boolean,
            val accepted: Boolean = true,
            val reportsOwn: Boolean = true,
        )
        listOf(
            Case("saved in the middle goes on", at(0), saved, mapOf(0 to savedOutcome), 0, false),
            Case("saved the last one ends the batch", at(2), saved, mapOf(2 to savedOutcome), 0, true),
            Case("an output ends only once", at(0, 0 to savedOutcome), BatchEvent.Failed(timeout), mapOf(0 to savedOutcome), 0, false, accepted = false),
            Case("failure in the middle goes on", at(0), BatchEvent.Failed(timeout), mapOf(0 to TargetOutcome.Failed(timeout)), 0, false),
            Case("failure of the last ends the batch", at(2), BatchEvent.Failed(timeout), mapOf(2 to TargetOutcome.Failed(timeout)), 0, true),
            Case("cancel fails the output and ends the batch", at(0), BatchEvent.Failed(cancelled), mapOf(0 to TargetOutcome.Failed(cancelled)), 0, true),
            Case(
                "timeout while exporting skips the rest", at(0), BatchEvent.Abort(timeout),
                (0..2).associateWith { TargetOutcome.Failed(timeout) }, 2, true,
            ),
            Case(
                "cancel between outputs skips only the next", at(0, 0 to savedOutcome), BatchEvent.Abort(cancelled),
                mapOf(0 to savedOutcome, 1 to TargetOutcome.Failed(cancelled)), 1, true, reportsOwn = false,
            ),
            Case(
                "timeout between outputs skips all the rest", at(0, 0 to savedOutcome), BatchEvent.Abort(timeout),
                mapOf(0 to savedOutcome, 1 to TargetOutcome.Failed(timeout), 2 to TargetOutcome.Failed(timeout)), 2, true, reportsOwn = false,
            ),
            Case("abort after the last output changes nothing", at(2, 2 to savedOutcome), BatchEvent.Abort(cancelled), mapOf(2 to savedOutcome), 0, false, accepted = false),
        ).forEach { c ->
            val step = BatchReducer.reduce(c.state, c.event)
            assertEquals(c.name, c.outcomes, step.state.outcomes)
            assertEquals("${c.name}: skipped", c.skipped, step.skipped)
            assertEquals("${c.name}: endsBatch", c.endsBatch, step.endsBatch)
            assertEquals("${c.name}: accepted", c.accepted, step.accepted)
            assertEquals("${c.name}: reportsOwn", c.reportsOwn, step.reportsOwn)
        }
    }

    @Test
    fun reduce_ignoresEventsOfAnIdleSession() {
        val step = BatchReducer.reduce(ExportSessionState(), saved)
        assertFalse(step.accepted)
        assertEquals(emptyMap<Int, TargetOutcome>(), step.state.outcomes)
    }
}
