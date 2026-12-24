package com.klipo.klipo_mobile

import android.content.Context
import com.klipo.klipo_mobile.engine.VideoEngine
import com.klipo.klipo_mobile.engine.media3.Media3VideoEngine

/** The app-wide engine, shared by the UI bridge and the export service. */
object EngineHolder {
    @Volatile
    private var engine: VideoEngine? = null

    fun get(context: Context): VideoEngine =
        engine ?: synchronized(this) {
            engine ?: Media3VideoEngine(context.applicationContext).also { engine = it }
        }
}
