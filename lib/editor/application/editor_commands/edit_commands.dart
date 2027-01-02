import '../../domain/media_time.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../editor_state.dart';

/// Read and write access to the editor's state: what the command groups use
/// to apply an edit without knowing the controller that owns it.
class EditorStore {
  EditorStore(this._read, this._write);

  final EditorState Function() _read;
  final void Function(EditorState) _write;

  EditorState get state => _read();

  set state(EditorState value) => _write(value);
}

/// Base of a group of edits: they read and replace the editor state through
/// the shared [store].
abstract class EditCommands {
  EditCommands(this.store);

  final EditorStore store;

  EditorState get state => store.state;

  set state(EditorState value) => store.state = value;

  /// [edited] with the overlays locked to an audio following it, when the
  /// edit moved that audio (see [LinkedEdits.followLocked]): what every
  /// commit goes through.
  Project settled(Project edited) => edited.followLocked(state.project);

  /// Commits [edited] (see [settled]) as one history step, with [selection]
  /// and the playhead sent to [focusUs] when given: how every command lands
  /// an edit.
  void commit(
    Project edited, {
    EditorSelection? selection,
    TimelineUs? focusUs,
  }) => state = EditorState(
    history: state.history.commit(settled(edited)),
    selection: selection,
    focusUs: focusUs,
  );

  /// Commits [edited] as one history step, keeping the selection. Nothing
  /// changes during a trim or when [edited] is the current project.
  void commitKeepingSelection(Project edited) {
    if (state.trim != null || edited == state.project) return;
    commit(edited, selection: state.selection);
  }
}
