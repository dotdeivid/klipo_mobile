import '../domain/history.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'trim_controller.dart';

/// What the editor has selected: a video clip, an audio or an overlay.
sealed class EditorSelection {
  const EditorSelection(this.id);

  final String id;

  /// The selection of [id] as [project] classifies it.
  static EditorSelection of(Project project, String id) {
    if (project.isAudio(id)) return AudioSelection(id);
    if (project.isOverlay(id)) return OverlaySelection(id);
    return VideoSelection(id);
  }
}

class VideoSelection extends EditorSelection {
  const VideoSelection(super.id);
}

class AudioSelection extends EditorSelection {
  const AudioSelection(super.id);
}

class OverlaySelection extends EditorSelection {
  const OverlaySelection(super.id);
}

class EditorState {
  const EditorState({
    required this.history,
    this.draft,
    this.selection,
    this.trim,
    this.focusUs,
  });

  final History<Project> history;

  /// Project shown while a trim is in progress, not yet in [history].
  final Project? draft;
  final EditorSelection? selection;
  final TrimSession? trim;

  /// Timeline position the playhead should move to after this edit, if any.
  final int? focusUs;

  Project get project => draft ?? history.present;

  bool get canUndo => trim == null && history.canUndo;

  bool get canRedo => trim == null && history.canRedo;

  /// Id of the selected video clip, audio or overlay.
  String? get selectedClipId => selection?.id;

  /// Whether the selection is an audio rather than a video clip.
  bool get audioSelected => selection is AudioSelection;

  /// Whether the selection is an overlay (text or picture).
  bool get overlaySelected => selection is OverlaySelection;

  /// The selected overlay, or null.
  Overlay? get selectedOverlay {
    final selected = selection;
    return selected is OverlaySelection
        ? project.findOverlay(selected.id)
        : null;
  }

  /// Audios and overlays can always be deleted; the last video clip cannot.
  bool get canDelete =>
      trim == null &&
      selection != null &&
      (audioSelected || overlaySelected || project.clips.length > 1);
}
