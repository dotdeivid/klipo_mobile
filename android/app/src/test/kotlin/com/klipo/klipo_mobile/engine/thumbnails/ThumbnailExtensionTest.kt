package com.klipo.klipo_mobile.engine.thumbnails

import org.junit.Assert.assertEquals
import org.junit.Test

class ThumbnailExtensionTest {
    @Test
    fun thumbnailExtension_followsTheEncodedFormat() {
        val png = byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte(), 0x0D)
        val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte())
        assertEquals(".png", thumbnailExtension(png))
        assertEquals(".jpg", thumbnailExtension(jpeg))
        assertEquals(".jpg", thumbnailExtension(ByteArray(0)))
    }
}
