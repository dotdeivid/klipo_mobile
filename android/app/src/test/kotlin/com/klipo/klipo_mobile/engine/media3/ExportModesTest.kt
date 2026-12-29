package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertEquals
import org.junit.Test

class ExportModesTest {
    private val plain = ModeClip(
        isImage = false, hasFades = false, hasLook = false, speedChanged = false,
        startUs = 0, endUs = 10_000_000, volume = 1f, sourceDurationUs = 10_000_000, sourceIsMp4 = true,
    )
    private val none = ModeContext(hasCanvas = false, hasAudios = false, hasOverlays = false, needsFrameDrop = false, lowQuality = false)
    private val reencode = listOf(ExportMode.REENCODE)

    @Test
    fun choose_picksTheLightestWayThatKeepsTheCuts() {
        data class Case(val name: String, val clips: List<ModeClip>, val context: ModeContext, val expected: List<ExportMode>)
        listOf(
            Case("untouched clip is copied", listOf(plain), none, listOf(ExportMode.COPY, ExportMode.REENCODE)),
            Case("trimmed mp4 uses an edit list", listOf(plain.copy(startUs = 1_000_000)), none, listOf(ExportMode.EDIT_LIST_TRIM, ExportMode.REENCODE)),
            Case("trimmed at the end only uses an edit list", listOf(plain.copy(endUs = 5_000_000)), none, listOf(ExportMode.EDIT_LIST_TRIM, ExportMode.REENCODE)),
            Case("trimmed non-mp4 is re-encoded", listOf(plain.copy(startUs = 1_000_000, sourceIsMp4 = false)), none, reencode),
            Case("changed volume is re-encoded", listOf(plain.copy(volume = 0.5f)), none, reencode),
            Case("fades re-encode", listOf(plain.copy(hasFades = true)), none, reencode),
            Case("a look re-encodes", listOf(plain.copy(hasLook = true)), none, reencode),
            Case("speed re-encodes", listOf(plain.copy(speedChanged = true)), none, reencode),
            Case("a picture re-encodes", listOf(plain.copy(isImage = true)), none, reencode),
            Case("several clips re-encode", listOf(plain, plain), none, reencode),
            Case("no clips re-encode", emptyList(), none, reencode),
            Case("canvas re-encodes", listOf(plain), none.copy(hasCanvas = true), reencode),
            Case("mixed audios re-encode", listOf(plain), none.copy(hasAudios = true), reencode),
            Case("overlays re-encode", listOf(plain), none.copy(hasOverlays = true), reencode),
            Case("frame drop re-encodes", listOf(plain), none.copy(needsFrameDrop = true), reencode),
            Case("low quality re-encodes", listOf(plain), none.copy(lowQuality = true), reencode),
        ).forEach { c -> assertEquals(c.name, c.expected, ExportModes.choose(c.clips, c.context)) }
    }
}
