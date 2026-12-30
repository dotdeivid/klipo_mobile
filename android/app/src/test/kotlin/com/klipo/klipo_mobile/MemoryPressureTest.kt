package com.klipo.klipo_mobile

import android.content.ComponentCallbacks2
import org.junit.Assert.assertEquals
import org.junit.Test

@Suppress("DEPRECATION")
class MemoryPressureTest {
    @Test
    fun isMemoryPressure_ignoresUiHiddenAndTrimsOnRealPressure() {
        listOf(
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE to false,
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW to true,
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL to true,
            ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN to false, // a picker opening is not pressure
            ComponentCallbacks2.TRIM_MEMORY_BACKGROUND to true,
            ComponentCallbacks2.TRIM_MEMORY_MODERATE to true,
            ComponentCallbacks2.TRIM_MEMORY_COMPLETE to true,
        ).forEach { (level, expected) -> assertEquals(level.toString(), expected, isMemoryPressure(level)) }
    }
}
