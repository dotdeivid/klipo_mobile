package com.klipo.klipo_mobile.engine.media3

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UriStampTest {
    @Test
    fun stampColumns_usesTheColumnTheProviderHas() {
        // MediaStore has no document `last_modified` column: it must ask for `date_modified`.
        assertArrayEquals(arrayOf("_size", "date_modified"), stampColumns("media"))
        assertArrayEquals(arrayOf("_size", "last_modified"), stampColumns("com.android.providers.downloads.documents"))
        assertArrayEquals(arrayOf("_size", "last_modified"), stampColumns(null))
    }

    @Test
    fun formatStamp_isNullOnlyWhenNothingIsKnown() {
        assertNull(formatStamp(null, null))
        assertEquals("10:null", formatStamp(10, null))
        assertEquals("null:5", formatStamp(null, 5))
        assertEquals("10:5", formatStamp(10, 5))
    }
}
