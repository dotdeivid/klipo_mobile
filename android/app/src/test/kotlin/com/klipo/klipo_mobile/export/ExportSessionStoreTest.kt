package com.klipo.klipo_mobile.export

import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportWarning
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ExportSessionStoreTest {
    private val request = ExportRequest(emptyList(), emptyList(), targets = List(3) { ExportTarget() })
    private val noSpace = EngineException(EngineErrorCode.NO_SPACE, "full")

    @Test
    fun session_keepsTheRealOutcomeOfEveryTargetForAReattachedUi() {
        val store = ExportSessionStore()
        assertFalse(store.state.value.running)

        assertTrue(store.tryStart(request))
        assertFalse("a second session is refused", store.tryStart(request))

        store.beginTarget(0)
        store.setPercent(40)
        store.record(0, TargetOutcome.Saved("content://a", listOf(ExportWarning.HdrToSdr)))
        store.beginTarget(1)
        store.record(1, TargetOutcome.Failed(noSpace))
        store.record(1, TargetOutcome.Saved("content://b", emptyList())) // first outcome stands
        store.beginTarget(2)
        store.setPercent(10)

        val seen = store.state.value
        assertEquals(request, seen.request)
        assertEquals(2 to 10, seen.index to seen.percent)
        assertEquals(setOf(0, 1), seen.outcomes.keys)
        assertEquals(listOf(ExportWarning.HdrToSdr), (seen.outcomes[0] as TargetOutcome.Saved).warnings)
        assertEquals(noSpace, (seen.outcomes[1] as TargetOutcome.Failed).error)

        store.finish()
        assertNull(store.state.value.request)
        store.setPercent(99) // progress after the end is ignored
        assertEquals(10, store.state.value.percent)
        assertEquals(2, store.state.value.outcomes.size)

        assertTrue("the next session starts clean", store.tryStart(request))
        assertTrue(store.state.value.outcomes.isEmpty())
    }

    @Test
    fun audioOnly_survivesFinishSoTheResultNotificationKnowsTheKind() {
        listOf(
            listOf(ExportTarget(audioOnly = true)) to true,
            listOf(ExportTarget(audioOnly = true), ExportTarget()) to false,
            listOf(ExportTarget()) to false,
        ).forEach { (targets, expected) ->
            val store = ExportSessionStore()
            assertTrue(store.tryStart(ExportRequest(emptyList(), emptyList(), targets = targets)))
            store.finish()
            assertEquals(targets.toString(), expected, store.state.value.audioOnly)
        }
    }
}
