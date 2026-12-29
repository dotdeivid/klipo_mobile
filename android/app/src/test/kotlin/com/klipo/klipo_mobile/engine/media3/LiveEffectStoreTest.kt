package com.klipo.klipo_mobile.engine.media3

import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.LiveClip
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveEffectStoreTest {
    private fun clip(volume: Float = 1f) = EngineClip(
        sourceUri = "content://a",
        sourceDurationUs = 10_000_000,
        startUs = 0,
        endUs = 10_000_000,
        volume = volume,
    )

    private fun store(clips: Int = 2, audios: Int = 1) =
        LiveEffectStore().also { it.load(List(clips) { clip() }, List(audios) { clip() }) }

    @Test
    fun updateRejectsCountsThatDoNotMatchTheLoadedClipsAndIgnoresAnEmptyPush() {
        val store = store()
        // Nothing loaded on the Dart side: a no-op, not an error.
        assertEquals(
            LiveEffectStore.Change(filters = false, adjusts = false, visual = false),
            store.update(emptyList(), emptyList(), muted = true),
        )
        assertThrows(LiveParamsMismatch::class.java) {
            store.update(listOf(LiveClip(volume = 1f)), listOf(LiveClip(volume = 1f)), muted = false)
        }
        assertThrows(LiveParamsMismatch::class.java) {
            store.update(List(2) { LiveClip(volume = 1f) }, emptyList(), muted = false)
        }
        // A rejected update changes nothing.
        assertEquals(1f, store.clipGain(0))
    }

    @Test
    fun updateReportsWhatChangedAndAppliesIt() {
        val store = store()
        val base = List(2) { LiveClip(volume = 1f) }

        val sound = store.update(base.map { it.copy(volume = 0.5f) }, listOf(LiveClip(volume = 2f)), muted = false)
        assertEquals(LiveEffectStore.Change(filters = false, adjusts = false, visual = false), sound)
        assertEquals(0.5f, store.clipGain(1))
        assertEquals(2f, store.audioGain(0))

        val filtered = store.update(listOf(base[0].copy(lutAsset = "lut"), base[1]), listOf(LiveClip(volume = 1f)), muted = true)
        assertEquals(LiveEffectStore.Change(filters = true, adjusts = false, visual = true), filtered)
        assertEquals("lut", store.filter(0))
        assertEquals(0f, store.clipGain(0))

        val adjusted = store.update(
            listOf(base[0].copy(lutAsset = "lut"), base[1].copy(adjust = ColorAdjust(brightness = 10), fadeInUs = 5)),
            listOf(LiveClip(volume = 1f)),
            muted = true,
        )
        assertTrue(adjusted.adjusts)
        assertFalse(adjusted.filters)
        assertEquals(5L, store.fadeInUs(1))
    }
}
