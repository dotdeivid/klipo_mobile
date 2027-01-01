import '../../domain/media_time.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../editor_state.dart';
import '../trim_rules.dart';
import 'edit_commands.dart';

/// The frames of a trim drag: a draft until the drag ends, then one history
/// step.
class TrimCommands extends EditCommands {
  TrimCommands(super.store);

  void beginTrim(String clipId, TrimEdge edge) {
    if (state.trim != null) return;
    final trim = TrimRules.begin(state.project, clipId, edge);
    if (trim == null) return;
    state = EditorTrimming(
      history: state.history,
      draft: trim.base,
      selection: EditorSelection.of(trim.base, clipId),
      trim: trim,
    );
  }

  /// Moves the dragged edge of a clip or audio to [edgeUs] of its source.
  void updateTrim(SourceUs edgeUs) =>
      _update((trim) => TrimRules.draftAt(trim, edgeUs));

  /// Moves the dragged edge of an overlay to [edgeUs] of the timeline.
  void updateOverlayTrim(TimelineUs edgeUs) =>
      _update((trim) => TrimRules.draftOverlayAt(trim, edgeUs));

  void _update(Project Function(TrimSession trim) draft) {
    final trim = state.trim;
    if (trim == null) return;
    state = EditorTrimming(
      history: state.history,
      draft: draft(trim),
      selection: state.selection,
      trim: trim,
    );
  }

  /// Commits the drag as one step and puts the playhead on the edited edge.
  void endTrim() {
    final trim = state.trim;
    if (trim == null) return;
    // The playback keeps its frame; see PlaybackController. Locked overlays
    // follow from the project before the drag: the draft only knows itself.
    state = EditorState(
      history: state.history.commit(state.project.followLocked(trim.base)),
      selection: state.selection,
    );
  }
}
