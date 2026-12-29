package com.klipo.klipo_mobile.engine.media3

/** The ways an export can write its output, from the lightest to the heaviest. */
internal enum class ExportMode { COPY, EDIT_LIST_TRIM, REENCODE }

/** What [ExportModes.choose] needs to know of the only clip of an export, in plain values. */
internal data class ModeClip(
    val isImage: Boolean,
    val hasFades: Boolean,
    val hasLook: Boolean,
    /** Speed other than 1x, constant or by steps. */
    val speedChanged: Boolean,
    val startUs: Long,
    val endUs: Long,
    val volume: Float,
    val sourceDurationUs: Long,
    val sourceIsMp4: Boolean,
)

/** What the export does to the frames and the sound, apart from the clips themselves. */
internal data class ModeContext(
    val hasCanvas: Boolean,
    val hasAudios: Boolean,
    val hasOverlays: Boolean,
    val needsFrameDrop: Boolean,
    val lowQuality: Boolean,
)

internal object ExportModes {
    /**
     * The ways to try, in order: a lighter one that fails falls back to the next. [clips] are the video
     * clips of the export, in plain values.
     */
    fun choose(clips: List<ModeClip>, context: ModeContext): List<ExportMode> {
        // Composing on a canvas always draws new frames.
        // Mixing audios in produces a new soundtrack.
        // Overlays are drawn on every frame.
        // A color filter changes every frame too (see the single-clip check below).
        // Dropping frames or encoding at a lower quality needs the frames decoded too.
        if (context.hasCanvas || context.hasAudios || context.hasOverlays || context.needsFrameDrop || context.lowQuality) {
            return listOf(ExportMode.REENCODE)
        }
        val clip = clips.singleOrNull()
            ?.takeUnless { it.isImage || it.hasFades || it.hasLook || it.speedChanged }
            ?: return listOf(ExportMode.REENCODE)
        return when {
            // A copy keeps the original sound, so the volume must be unchanged.
            clip.startUs == 0L && clip.endUs >= clip.sourceDurationUs && clip.volume == 1f ->
                listOf(ExportMode.COPY, ExportMode.REENCODE)
            // An edit list keeps the trimmed media in the file; processed
            // sound would not line up with it.
            clip.sourceIsMp4 && clip.volume == 1f -> listOf(ExportMode.EDIT_LIST_TRIM, ExportMode.REENCODE)
            else -> listOf(ExportMode.REENCODE)
        }
    }
}
