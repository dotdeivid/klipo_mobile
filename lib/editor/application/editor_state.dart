import '../domain/history.dart';
import '../domain/media_time.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'trim_rules.dart';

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

/// The editor's state: the project's [history] and the [selection], either
/// at rest ([EditorIdle]) or while a trim handle is dragged ([EditorTrimming]),
/// where the edited project is a draft not yet in the history. A draft exists
/// exactly while a trim does, so the two can never disagree.
sealed class EditorState {
  const EditorState._({required this.history, this.selection});

  /// At rest. [focusUs] is the timeline position the playhead should move to
  /// after this edit, if any.
  const factory EditorState({
    required History<Project> history,
    EditorSelection? selection,
    TimelineUs? focusUs,
  }) = EditorIdle;

  final History<Project> history;
  final EditorSelection? selection;

  /// The project being edited: the draft while trimming, else the history's
  /// present.
  Project get project;

  /// The trim in progress, or null.
  TrimSession? get trim => null;

  /// Timeline position the playhead should move to after this edit, if any.
  TimelineUs? get focusUs => null;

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

/// Nothing is being dragged: the project is the history's present.
class EditorIdle extends EditorState {
  const EditorIdle({required super.history, super.selection, this.focusUs})
    : super._();

  @override
  final TimelineUs? focusUs;

  @override
  Project get project => history.present;
}

/// A trim handle is being dragged: [project] is the [draft] it produces, which
/// the history only gets when the drag ends.
class EditorTrimming extends EditorState {
  const EditorTrimming({
    required super.history,
    required this.trim,
    required this.draft,
    super.selection,
  }) : super._();

  @override
  final TrimSession trim;

  /// Project shown while the trim is in progress, not yet in [history].
  final Project draft;

  @override
  Project get project => draft;
}
