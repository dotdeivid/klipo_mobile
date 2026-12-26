package com.klipo.klipo_mobile.engine

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class FrameStoreTest {
    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun deleteUnused_keepsReferencedAndRecentFrames() {
        val dir = folder.newFolder("frames")
        val store = FrameStore(dir)
        val now = 10_000_000L
        fun frame(name: String, ageMs: Long) = File(dir, name).apply {
            writeText("x")
            setLastModified(now - ageMs)
        }
        val used = frame("used.jpg", 2_000_000)
        val orphan = frame("orphan.jpg", 2_000_000)
        val recent = frame("recent.jpg", 1_000)

        val deleted = store.deleteUnused(listOf("file://${used.absolutePath}"), now, graceMs = 60_000)

        assertEquals(1, deleted)
        assertTrue(used.exists())
        assertTrue("an unsaved project may still use it", recent.exists())
        assertTrue(!orphan.exists())
    }
}
