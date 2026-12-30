package com.klipo.klipo_mobile

import android.app.Application
import android.content.ComponentCallbacks2
import android.content.Context
import com.klipo.klipo_mobile.engine.media3.FilterLuts
import com.klipo.klipo_mobile.engine.media3.Media3VideoEngine
import com.klipo.klipo_mobile.engine.VideoEngine
import com.klipo.klipo_mobile.export.ExportCoordinator

/**
 * The composition root: owns the process-wide objects (the engine, the export coordinator) and hands them to the
 * Activity and the export service, which both outlive each other. No DI framework: whoever needs one reads it from
 * here ([klipo]) and passes the role it uses down by constructor.
 */
class KlipoApplication : Application() {
    private val engineHolder = lazy<VideoEngine> { Media3VideoEngine(this, FilterLuts()) }

    /** The engine, built on first use. */
    val engine: VideoEngine by engineHolder

    val exportCoordinator = ExportCoordinator()

    // Registered on the Application, not the Activity: caches must also trim while the export service runs
    // without any Activity.
    @Suppress("DEPRECATION")
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (isMemoryPressure(level) && engineHolder.isInitialized()) engine.trimMemory()
    }
}

/** The [KlipoApplication] of this process. */
val Context.klipo: KlipoApplication get() = applicationContext as KlipoApplication

/**
 * Whether a [ComponentCallbacks2] trim [level] is real memory pressure. TRIM_MEMORY_UI_HIDDEN (20) only says the UI
 * went away (e.g. a system picker opened) and sits between the running and the background bands: not pressure.
 */
@Suppress("DEPRECATION")
internal fun isMemoryPressure(level: Int): Boolean =
    level in ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW..ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
        level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND
