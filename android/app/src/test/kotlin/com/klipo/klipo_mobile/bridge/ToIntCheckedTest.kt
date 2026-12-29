package com.klipo.klipo_mobile.bridge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class ToIntCheckedTest {
    @Test
    fun toIntChecked_convertsInRangeAndRejectsTheRest() {
        assertEquals(0, 0L.toIntChecked("x"))
        assertEquals(Int.MIN_VALUE, Int.MIN_VALUE.toLong().toIntChecked("x"))
        assertEquals(Int.MAX_VALUE, Int.MAX_VALUE.toLong().toIntChecked("x"))
        for (value in listOf(Int.MAX_VALUE + 1L, Int.MIN_VALUE - 1L, Long.MAX_VALUE)) {
            try {
                value.toIntChecked("width")
                fail("$value should not fit")
            } catch (e: IllegalArgumentException) {
                assertTrue(e.message!!.startsWith("width is out of range"))
            }
        }
    }
}
