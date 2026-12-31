// Non-destructive project edits, split by concern. Each returns a new
// [Project], or the same instance when the edit does not apply (unknown clip,
// nothing to change, invalid cut).
export 'audio_edits.dart';
export 'clip_effect_edits.dart';
export 'clip_trim_edits.dart';
export 'linked_edits.dart';
export 'overlay.dart';
export 'overlay_edits.dart';
export 'project_edit_support.dart'
    show minClipDurationUs, minClipSource, minClipTimeline;
export 'project_queries.dart';
export 'structure_edits.dart';
