package com.klipo.klipo_mobile.engine.media3

import android.media.MediaFormat
import org.junit.Assert.assertEquals
import org.junit.Test

class HdrRebuildTest {
    @Test
    fun `rebuilds only when the look flips and some clip is HDR`() {
        // builtWithLook, withLook, anyHdr, expected
        val cases = listOf(
            listOf(false, true, true, true),
            listOf(true, false, true, true),
            listOf(false, true, false, false),
            listOf(true, false, false, false),
            listOf(false, false, true, false),
            listOf(true, true, true, false),
        )
        for ((built, now, hdr, expected) in cases) {
            assertEquals("built=$built now=$now hdr=$hdr", expected, needsHdrRebuild(built, now) { hdr })
        }
        // The sources are not probed when the look did not flip.
        var probed = false
        needsHdrRebuild(true, true) { probed = true; true }
        assertEquals(false, probed)
    }

    @Test
    fun `PQ and HLG transfers are HDR`() {
        assertEquals(true, isHdrTransfer(MediaFormat.COLOR_TRANSFER_ST2084))
        assertEquals(true, isHdrTransfer(MediaFormat.COLOR_TRANSFER_HLG))
        assertEquals(false, isHdrTransfer(MediaFormat.COLOR_TRANSFER_SDR_VIDEO))
        assertEquals(false, isHdrTransfer(null))
    }
}
