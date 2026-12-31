import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/application/projects_controller.dart';
import '../domain/history.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'autosave_controller.dart';
import 'editor_commands/audio_commands.dart';
import 'editor_commands/clip_commands.dart';
import 'editor_commands/edit_commands.dart';
import 'editor_commands/overlay_commands.dart';
import 'editor_commands/trim_commands.dart';
import 'editor_state.dart';

export 'editor_state.dart';
export 'trim_rules.dart' show TrimEdge, TrimSession;

/// Edits the project. Every edit goes through [History], except the frames
/// of a trim drag, which are committed together when the drag ends.
///
/// The controller owns the state, the selection, undo/redo and the autosave.
/// The edits themselves live in the command groups ([ClipCommands],
/// [AudioCommands], [OverlayCommands], [TrimCommands]), which it exposes as
/// [clips], [audios], [overlays] and [trims]: a new command is written once,
/// in its group.
class EditorController extends Notifier<EditorState> {
  @override
  EditorState build() {
    // Each committed edit is saved shortly after, so a crash loses little.
    final autosave = _autosave = AutosaveController(
      present: () => state.history.present,
      save: (id, project) =>
          ref.read(projectsProvider.notifier).save(id, project),
    );
    listenSelf(
      (previous, next) => autosave.onPresentChanged(
        previous?.history.present,
        next.history.present,
      ),
    );
    ref.onDispose(autosave.dispose);
    final store = EditorStore(() => state, (next) => state = next);
    _clips = ClipCommands(store);
    _audios = AudioCommands(store);
    _overlays = OverlayCommands(store);
    _trims = TrimCommands(store);
    return EditorState(history: History(Project()));
  }

  /// How long after the last edit the project is saved.
  static const autosaveDelay = AutosaveController.delay;

  late AutosaveController _autosave;
  late ClipCommands _clips;
  late AudioCommands _audios;
  late OverlayCommands _overlays;
  late TrimCommands _trims;

  /// The edits of the video strip and its effects (split, volume, filter,
  /// speed, canvas, ...): `editor.clips.setVolume(...)`.
  ClipCommands get clips => _clips;

  /// The edits of the audio row.
  AudioCommands get audios => _audios;

  /// The edits of the text and picture rows.
  OverlayCommands get overlays => _overlays;

  /// The trim drag: `editor.trims.beginTrim(...)`.
  TrimCommands get trims => _trims;

  /// Opens [project]. A saved one passes its [id]; a new one gets an id and
  /// is written on the first [saveIfChanged].
  void open(Project project, {String? id}) {
    _autosave.open(project, id: id, newId: ProjectsController.newId);
    state = EditorState(history: History(project));
  }

  /// Saves the project unless it is unchanged since it was opened or last
  /// saved. A trim in progress is not saved: only committed edits are.
  Future<void> saveIfChanged() => _autosave.saveIfChanged();

  /// Selects [clipId], or clears the selection when null or already selected.
  void toggleSelection(String? clipId) {
    if (state.trim != null) return;
    state = EditorState(
      history: state.history,
      selection: clipId == null || clipId == state.selectedClipId
          ? null
          : EditorSelection.of(state.project, clipId),
    );
  }

  /// Applies [change] to the project of every undo and redo step, with no
  /// step of its own: for what is found out later rather than edited (the
  /// word times of lyrics), so undoing keeps it. Returns false, changing
  /// nothing, while a trim is in progress: try again once it ends.
  bool amend(Project Function(Project project) change) {
    if (state.trim != null) return false;
    state = EditorState(
      history: state.history.amend(change),
      selection: state.selection,
      // No focus: the one of the last command already moved the playhead,
      // and carrying it would send the playhead back there.
    );
    return true;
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
      selection:
          selected != null &&
              (history.present.findClip(selected) != null ||
                  history.present.isOverlay(selected))
          ? state.selection
          : null,
    );
  }
}

final editorProvider = NotifierProvider<EditorController, EditorState>(
  EditorController.new,
);
