import '../../domain/clip.dart';
import '../../domain/project_edits.dart';
import '../editor_state.dart';
import 'edit_commands.dart';

/// Edits of the text and picture rows.
class OverlayCommands extends EditCommands {
  OverlayCommands(super.store);

  /// Adds an overlay with [content] at [startUs] (see
  /// [OverlayEdits.addOverlay]), selects it and returns its id. One history
  /// step. Null while a trim is in progress.
  String? addOverlay(
    OverlayContent content, {
    required TimelineUs startUs,
    TimelineUs? durationUs,
    OverlayPlacement placement = const OverlayPlacement(),
  }) {
    if (state.trim != null) return null;
    final id = newClipId();
    state = EditorState(
      history: state.history.commit(
        settled(
          state.project.addOverlay(
            content,
            startUs: startUs,
            durationUs: durationUs,
            placement: placement,
            newId: () => id,
          ),
        ),
      ),
      selection: OverlaySelection(id),
    );
    return id;
  }

  /// Applies [edit] to overlay [id] (content, placement or range); one
  /// history step, so call it once per gesture or sheet.
  void updateOverlay(String id, Overlay Function(Overlay overlay) edit) =>
      commitKeepingSelection(state.project.updateOverlay(id, edit));

  /// Moves overlay [id] to start at [startUs] (see
  /// [OverlayEdits.moveOverlay]); it stays selected. One history step.
  void moveOverlay(String id, TimelineUs startUs) =>
      commitKeepingSelection(state.project.moveOverlayWithLocked(id, startUs));

  /// Locks overlay [id] to its audio, or unlocks it (see
  /// [OverlayContent.lockedToAudio]). One history step.
  void setLockedToAudio(String id, bool locked) =>
      commitKeepingSelection(state.project.setLockedToAudio(id, locked));

  /// Links overlay [id] to sound [soundId] (an audio or a video clip), locks
  /// it and places it over it (see [LinkedEdits.syncOverlayTo]); it stays
  /// selected. One history step.
  void syncTo(String id, String soundId) =>
      commitKeepingSelection(state.project.syncOverlayTo(id, soundId));
}
