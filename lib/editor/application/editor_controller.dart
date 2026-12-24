import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/history.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';

enum TrimEdge { start, end }

/// A handle drag in progress. Edits are computed from [base] so the whole
/// drag becomes a single history step.
class TrimSession {
  const TrimSession({
    required this.clipId,
    required this.edge,
    required this.base,
  });

  final String clipId;
  final TrimEdge edge;
  final Project base;
}

class EditorState {
  const EditorState({
    required this.history,
    this.draft,
    this.selectedClipId,
    this.trim,
    this.focusUs,
  });

  final History<Project> history;

  /// Project shown while a trim is in progress, not yet in [history].
  final Project? draft;
  final String? selectedClipId;
  final TrimSession? trim;

  /// Timeline position the playhead should move to after this edit, if any.
  final int? focusUs;

  Project get project => draft ?? history.present;

  bool get canUndo => trim == null && history.canUndo;

  bool get canRedo => trim == null && history.canRedo;

  bool get canDelete =>
      trim == null && selectedClipId != null && project.clips.length > 1;
}

/// Edits the project. Every edit goes through [History], except the frames
/// of a trim drag, which are committed together when the drag ends.
class EditorController extends Notifier<EditorState> {
  @override
  EditorState build() => EditorState(history: History(Project()));

  void open(Project project) => state = EditorState(history: History(project));

  /// Selects [clipId], or clears the selection when null or already selected.
  void toggleSelection(String? clipId) {
    if (state.trim != null) return;
    state = EditorState(
      history: state.history,
      selectedClipId: clipId == state.selectedClipId ? null : clipId,
    );
  }

  void beginTrim(String clipId, TrimEdge edge) {
    if (state.trim != null || state.project.indexOfClip(clipId) < 0) return;
    final base = state.project;
    state = EditorState(
      history: state.history,
      draft: base,
      selectedClipId: clipId,
      trim: TrimSession(clipId: clipId, edge: edge, base: base),
    );
  }

  /// Moves the dragged edge to [edgeUs] of the clip's source.
  void updateTrim(int edgeUs) {
    final trim = state.trim;
    if (trim == null) return;
    final draft = switch (trim.edge) {
      TrimEdge.start => trim.base.trimStart(trim.clipId, edgeUs),
      TrimEdge.end => trim.base.trimEnd(trim.clipId, edgeUs),
    };
    state = EditorState(
      history: state.history,
      draft: draft,
      selectedClipId: state.selectedClipId,
      trim: trim,
    );
  }

  /// Commits the drag as one step and puts the playhead on the edited edge.
  void endTrim() {
    final trim = state.trim;
    if (trim == null) return;
    // The playback keeps its frame; see PlaybackController.
    state = EditorState(
      history: state.history.commit(state.project),
      selectedClipId: state.selectedClipId,
    );
  }

  /// Splits the clip under [positionUs]. Returns false when it cannot.
  bool splitAt(int positionUs) {
    if (state.trim != null) return false;
    final project = state.project;
    final split = project.splitAt(positionUs);
    if (identical(split, project)) return false;
    state = EditorState(
      history: state.history.commit(split),
      selectedClipId: state.selectedClipId,
      focusUs: positionUs,
    );
    return true;
  }

  /// Deletes the selected clip and puts the playhead where it started.
  void deleteSelected() {
    final clipId = state.selectedClipId;
    if (!state.canDelete || clipId == null) return;
    final project = state.project;
    final focusUs = project.clipStartUs(project.indexOfClip(clipId));
    final remaining = project.remove(clipId);
    state = EditorState(
      history: state.history.commit(remaining),
      focusUs: focusUs.clamp(0, remaining.durationUs),
    );
  }

  void undo() {
    if (state.canUndo) _moveTo(state.history.undo());
  }

  void redo() {
    if (state.canRedo) _moveTo(state.history.redo());
  }

  void _moveTo(History<Project> history) {
    final selected = state.selectedClipId;
    state = EditorState(
      history: history,
      selectedClipId:
          selected != null && history.present.indexOfClip(selected) >= 0
          ? selected
          : null,
    );
  }
}

final editorProvider = NotifierProvider<EditorController, EditorState>(
  EditorController.new,
);
