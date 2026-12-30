package com.klipo.klipo_mobile.export

import org.junit.Assert.assertEquals
import org.junit.Test

class OutputSpecTest {
    @Test
    fun of_choosesTheOutputKind() {
        data class Case(val audioOnly: Boolean, val mime: String, val folder: String, val tempExtension: String)
        listOf(
            Case(false, "video/mp4", "Movies", "mp4"), // videos are unchanged
            Case(true, "audio/mp4", "Music", "m4a"),
        ).forEach {
            val spec = OutputSpec.of(it.audioOnly)
            assertEquals(it.toString(), Triple(it.mime, it.folder, it.tempExtension), Triple(spec.mimeType, spec.relativePath, spec.tempExtension))
            assertEquals(it.toString(), it.audioOnly, spec.isAudio)
        }
    }
}
