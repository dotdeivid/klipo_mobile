import '../editor_state.dart';
import '../trim_controller.dart';
import 'edit_commands.dart';

/// The frames of a trim drag: a draft until the drag ends, then one history
/// step.
class TrimCommands extends EditCommands {
  TrimCommands(super.store);

  void beginTrim(String clipId, TrimEdge edge) {
    if (state.trim != null) return;
    final trim = TrimController.begin(state.project, clipId, edge);
    if (trim == null) return;
    state = EditorState(
      history: state.history,
      draft: trim.base,
      selection: EditorSelection.of(trim.base, clipId),
      trim: trim,
    );
  }

  /// Moves the dragged edge to [edgeUs] of the clip's source.
  void updateTrim(int edgeUs) {
    final trim = state.trim;
    if (trim == null) return;
    state = EditorState(
      history: state.history,
      draft: TrimController.draftAt(trim, edgeUs),
      selection: state.selection,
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
      selection: state.selection,
    );
  }
}
