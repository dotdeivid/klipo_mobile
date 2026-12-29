package com.klipo.klipo_mobile.bridge

import android.content.Context
import java.io.File

/** Adapts the Pigeon [ProjectStorageApi] to the app's private files directory. */
class ProjectStorageBridge(private val context: Context) : ProjectStorageApi {
    override fun projectsDirectory(): String =
        File(context.filesDir, "projects").apply { mkdirs() }.absolutePath
}
