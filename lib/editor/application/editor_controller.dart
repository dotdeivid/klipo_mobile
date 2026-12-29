import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/application/projects_controller.dart';
import '../domain/canvas_format.dart';
import '../domain/clip.dart';
import '../domain/clip_transform.dart';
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
import 'trim_controller.dart';

export 'editor_state.dart';
export 'trim_controller.dart' show TrimEdge, TrimSession;

/// Edits the project. Every edit goes through [History], except the frames
/// of a trim drag, which are committed together when the drag ends.
///
/// The controller owns the state, the selection, undo/redo and the autosave.
/// The edits themselves live in the command groups ([ClipCommands],
/// [AudioCommands], [OverlayCommands], [TrimCommands]); each method below
/// forwards to the one that documents it.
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

  // Trim: see [TrimCommands].

  void beginTrim(String clipId, TrimEdge edge) =>
      _trims.beginTrim(clipId, edge);

  void updateTrim(int edgeUs) => _trims.updateTrim(edgeUs);

  void endTrim() => _trims.endTrim();

  // Video strip and effects: see [ClipCommands].

  bool splitAt(int positionUs) => _clips.splitAt(positionUs);

  bool freezeFrame(SourcePoint point, String frameUri) =>
      _clips.freezeFrame(point, frameUri);

  void deleteSelected({required int playheadUs}) =>
      _clips.deleteSelected(playheadUs: playheadUs);

  void setTransform(String clipId, ClipTransform transform) =>
      _clips.setTransform(clipId, transform);

  void setVolume(String clipId, double volume) =>
      _clips.setVolume(clipId, volume);

  void setFilter(String? clipId, String? filter) =>
      _clips.setFilter(clipId, filter);

  void setAdjust(String? clipId, ClipAdjust adjust) =>
      _clips.setAdjust(clipId, adjust);

  void setTransition(String clipId, ClipTransition? transition) =>
      _clips.setTransition(clipId, transition);

  void setFades(String clipId, {int? fadeInUs, int? fadeOutUs}) =>
      _clips.setFades(clipId, fadeInUs: fadeInUs, fadeOutUs: fadeOutUs);

  void clearEdgeEffects(String clipId, {required bool atStart}) =>
      _clips.clearEdgeEffects(clipId, atStart: atStart);

  void setSpeedRamps(
    String clipId, {
    int? inUs,
    double? inSpeed,
    int? outUs,
    double? outSpeed,
  }) => _clips.setSpeedRamps(
    clipId,
    inUs: inUs,
    inSpeed: inSpeed,
    outUs: outUs,
    outSpeed: outSpeed,
  );

  void setSpeed(String? clipId, double speed, {required int playheadUs}) =>
      _clips.setSpeed(clipId, speed, playheadUs: playheadUs);

  void duplicateSelected() => _clips.duplicateSelected();

  void moveClip(String clipId, int toIndex) => _clips.moveClip(clipId, toIndex);

  void replaceSelected(Clip source) => _clips.replaceSelected(source);

  void toggleVideoMuted() => _clips.toggleVideoMuted();

  void setCanvas(CanvasFormat canvas) => _clips.setCanvas(canvas);

  void append(List<VisualClip> clips) => _clips.append(clips);

  // Audio row: see [AudioCommands].

  void moveAudio(String audioId, int startUs) =>
      _audios.moveAudio(audioId, startUs);

  void appendAudios(List<AudioClip> audios) => _audios.appendAudios(audios);

  void addAudioAt(AudioClip audio, int startUs) =>
      _audios.addAudioAt(audio, startUs);

  String? addAudioWithOverlay(
    AudioClip audio,
    OverlayContent content, {
    required int startUs,
  }) => _audios.addAudioWithOverlay(audio, content, startUs: startUs);

  // Text and picture rows: see [OverlayCommands].

  String? addOverlay(
    OverlayContent content, {
    required int startUs,
    int? durationUs,
    OverlayPlacement placement = const OverlayPlacement(),
  }) => _overlays.addOverlay(
    content,
    startUs: startUs,
    durationUs: durationUs,
    placement: placement,
  );

  void updateOverlay(String id, Overlay Function(Overlay overlay) edit) =>
      _overlays.updateOverlay(id, edit);

  void moveOverlay(String id, int startUs) =>
      _overlays.moveOverlay(id, startUs);
}

final editorProvider = NotifierProvider<EditorController, EditorState>(
  EditorController.new,
);
