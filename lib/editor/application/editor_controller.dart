import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/application/projects_controller.dart';
import '../domain/canvas_format.dart';
import '../domain/clip.dart';
import '../domain/clip_transform.dart';
import '../domain/history.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'autosave_controller.dart';
import 'trim_controller.dart';

export 'trim_controller.dart' show TrimEdge, TrimSession;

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

/// Edits the project. Every edit goes through [History], except the frames
/// of a trim drag, which are committed together when the drag ends.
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
    return EditorState(history: History(Project()));
  }

  /// How long after the last edit the project is saved.
  static const autosaveDelay = AutosaveController.delay;

  late AutosaveController _autosave;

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

  /// Splits the clip under [positionUs], or the audio there when an audio
  /// is selected. Returns false when it cannot.
  bool splitAt(int positionUs) {
    if (state.trim != null) return false;
    final project = state.project;
    final selected = state.selectedClipId;
    if (state.overlaySelected) {
      final split = project.splitOverlayAt(selected!, positionUs);
      if (identical(split, project)) return false;
      state = EditorState(
        history: state.history.commit(split),
        selection: state.selection,
      );
      return true;
    }
    // With a video clip selected, only that clip is split.
    if (selected != null && !state.audioSelected) {
      final location = project.locate(positionUs);
      if (location == null ||
          project.clips[location.clipIndex].id != selected) {
        return false;
      }
    }
    final split = state.audioSelected
        ? project.splitAudioAt(positionUs)
        : project.splitAt(positionUs);
    if (identical(split, project)) return false;
    state = EditorState(
      history: state.history.commit(split),
      selection: state.selection,
      focusUs: positionUs,
    );
    return true;
  }

  /// Holds the frame at [point] as a picture of [frameUri] (see
  /// [StructureEdits.freezeAt]), selects it and puts the playhead on it. One
  /// history step. Returns false when the frame is no longer in the project.
  bool freezeFrame(SourcePoint point, String frameUri) {
    if (state.trim != null) return false;
    final project = state.project;
    final positionUs = project.positionOf(point);
    if (positionUs == null) return false;
    final stillId = newClipId();
    final edited = project.freezeAt(positionUs, frameUri, stillId: stillId);
    if (identical(edited, project)) return false;
    state = EditorState(
      history: state.history.commit(edited),
      selection: VideoSelection(stillId),
      focusUs: edited.clipStartUs(edited.indexOfClip(stillId)),
    );
    return true;
  }

  /// Deletes the selected clip. The playhead stays on the frame it shows,
  /// or moves to where the clip started if it was inside the clip.
  /// Deleting an audio leaves the playhead where it is.
  void deleteSelected({required int playheadUs}) {
    final clipId = state.selectedClipId;
    if (!state.canDelete || clipId == null) return;
    final project = state.project;
    if (state.overlaySelected) {
      state = EditorState(
        history: state.history.commit(project.removeOverlay(clipId)),
      );
      return;
    }
    if (state.audioSelected) {
      state = EditorState(
        history: state.history.commit(project.remove(clipId)),
      );
      return;
    }
    final index = project.indexOfClip(clipId);
    final startUs = project.clipStartUs(index);
    final endUs = startUs + project.clips[index].durationUs;
    final focusUs = playheadUs < startUs
        ? playheadUs
        : playheadUs >= endUs
        ? playheadUs - (endUs - startUs)
        : startUs;
    final remaining = project.remove(clipId);
    state = EditorState(
      history: state.history.commit(remaining),
      focusUs: focusUs.clamp(0, remaining.durationUs),
    );
  }

  /// Places clip [clipId] on the canvas; one history step per gesture.
  /// Audios have no picture: [clipId] must be a video clip.
  void setTransform(String clipId, ClipTransform transform) {
    if (state.trim != null) return;
    final project = state.project;
    final index = project.indexOfClip(clipId);
    if (index < 0 || project.clips[index].transform == transform) return;
    state = EditorState(
      history: state.history.commit(project.setTransform(clipId, transform)),
      selection: state.selection,
    );
  }

  /// Sets the volume of clip or audio [clipId]; 0 silences it. One history
  /// step.
  void setVolume(String clipId, double volume) =>
      _commitKeepingSelection(state.project.setVolume(clipId, volume));

  /// Sets the color filter of video clip [clipId], or of every video clip
  /// when null; a null [filter] removes it. One history step.
  void setFilter(String? clipId, String? filter) => _commitKeepingSelection(
    clipId == null
        ? state.project.setFilterOfAll(filter)
        : state.project.setFilter(clipId, filter),
  );

  /// Sets the color adjustments of video clip [clipId], or of every video clip
  /// when null. One history step.
  void setAdjust(String? clipId, ClipAdjust adjust) => _commitKeepingSelection(
    clipId == null
        ? state.project.setAdjustOfAll(adjust)
        : state.project.setAdjust(clipId, adjust),
  );

  /// Sets the transition of video clip [clipId] into the next one; null
  /// removes it (see [ProjectEdits.setTransition]). One history step.
  void setTransition(String clipId, ClipTransition? transition) =>
      _commitKeepingSelection(state.project.setTransition(clipId, transition));

  /// Sets the fades of a clip or audio (see [ProjectEdits.setFades]).
  void setFades(String clipId, {int? fadeInUs, int? fadeOutUs}) =>
      _commitKeepingSelection(
        state.project.setFades(
          clipId,
          fadeInUs: fadeInUs,
          fadeOutUs: fadeOutUs,
        ),
      );

  /// Removes the fade and the speed ramp at one end of clip [clipId], the
  /// start when [atStart]. One history step.
  void clearEdgeEffects(String clipId, {required bool atStart}) {
    final project = state.project;
    _commitKeepingSelection(
      atStart
          ? project.setFades(clipId, fadeInUs: 0).setSpeedRamps(clipId, inUs: 0)
          : project
                .setFades(clipId, fadeOutUs: 0)
                .setSpeedRamps(clipId, outUs: 0),
    );
  }

  /// Sets the progressive speed at the start and end of video clip [clipId]
  /// (see [ProjectEdits.setSpeedRamps]). One history step.
  void setSpeedRamps(
    String clipId, {
    int? inUs,
    double? inSpeed,
    int? outUs,
    double? outSpeed,
  }) => _commitKeepingSelection(
    state.project.setSpeedRamps(
      clipId,
      inUs: inUs,
      inSpeed: inSpeed,
      outUs: outUs,
      outSpeed: outSpeed,
    ),
  );

  /// Sets the speed of video clip [clipId], or of every video clip when
  /// null. The playhead stays on the frame it shows. One history step.
  void setSpeed(String? clipId, double speed, {required int playheadUs}) {
    if (state.trim != null) return;
    final project = state.project;
    final edited = clipId == null
        ? project.setSpeedOfAll(speed)
        : project.setSpeed(clipId, speed);
    if (identical(edited, project)) return;
    final anchor = project.sourceAt(playheadUs);
    state = EditorState(
      history: state.history.commit(edited),
      selection: state.selection,
      focusUs: anchor == null ? null : edited.positionOf(anchor),
    );
  }

  /// Places a copy of the selected clip or audio right after it and selects
  /// the copy; the playhead stays.
  void duplicateSelected() {
    final clipId = state.selectedClipId;
    if (state.trim != null || clipId == null) return;
    final copyId = newClipId();
    final edited = state.overlaySelected
        ? state.project.duplicateOverlay(clipId, newId: () => copyId)
        : state.project.duplicate(clipId, newId: () => copyId);
    if (identical(edited, state.project)) return;
    state = EditorState(
      history: state.history.commit(edited),
      selection: switch (state.selection!) {
        VideoSelection() => VideoSelection(copyId),
        AudioSelection() => AudioSelection(copyId),
        OverlaySelection() => OverlaySelection(copyId),
      },
    );
  }

  /// Moves video clip [clipId] to [toIndex] of the strip (see
  /// [ProjectEdits.moveClip]), selects it and puts the playhead on its start.
  void moveClip(String clipId, int toIndex) {
    if (state.trim != null) return;
    final edited = state.project.moveClip(clipId, toIndex);
    if (identical(edited, state.project)) return;
    state = EditorState(
      history: state.history.commit(edited),
      selection: VideoSelection(clipId),
      focusUs: edited.clipStartUs(edited.indexOfClip(clipId)),
    );
  }

  /// Moves audio [audioId] to start at [startUs] (see
  /// [ProjectEdits.moveAudio]); it stays selected. One history step.
  void moveAudio(String audioId, int startUs) =>
      _commitKeepingSelection(state.project.moveAudio(audioId, startUs));

  /// Adds an overlay with [content] at [startUs] (see
  /// [OverlayEdits.addOverlay]), selects it and returns its id. One history
  /// step. Null while a trim is in progress.
  String? addOverlay(
    OverlayContent content, {
    required int startUs,
    int? durationUs,
    OverlayPlacement placement = const OverlayPlacement(),
  }) {
    if (state.trim != null) return null;
    final id = newClipId();
    state = EditorState(
      history: state.history.commit(
        state.project.addOverlay(
          content,
          startUs: startUs,
          durationUs: durationUs,
          placement: placement,
          newId: () => id,
        ),
      ),
      selection: OverlaySelection(id),
    );
    return id;
  }

  /// Applies [edit] to overlay [id] (content, placement or range); one
  /// history step, so call it once per gesture or sheet.
  void updateOverlay(String id, Overlay Function(Overlay overlay) edit) =>
      _commitKeepingSelection(state.project.updateOverlay(id, edit));

  /// Moves overlay [id] to start at [startUs] (see
  /// [OverlayEdits.moveOverlay]); it stays selected. One history step.
  void moveOverlay(String id, int startUs) =>
      _commitKeepingSelection(state.project.moveOverlay(id, startUs));

  /// Points the selected clip or audio at [source] (see
  /// [ProjectEdits.replaceSource]). One history step.
  void replaceSelected(Clip source) {
    if (state.trim != null) return;
    final clipId = state.selectedClipId;
    if (clipId == null) return;
    _commitKeepingSelection(state.project.replaceSource(clipId, source));
  }

  /// Silences or restores the sound of every video.
  void toggleVideoMuted() => _commitKeepingSelection(
    state.project.copyWith(videoMuted: !state.project.videoMuted),
  );

  /// Changes the shape of the canvas; one history step, none when unchanged.
  void setCanvas(CanvasFormat canvas) =>
      _commitKeepingSelection(state.project.copyWith(canvas: canvas));

  void _commitKeepingSelection(Project edited) {
    if (state.trim != null || edited == state.project) return;
    state = EditorState(
      history: state.history.commit(edited),
      selection: state.selection,
    );
  }

  /// Adds [clips] at the end and moves the playhead to the first of them.
  void append(List<Clip> clips) {
    if (clips.isEmpty || state.trim != null) return;
    final project = state.project;
    state = EditorState(
      history: state.history.commit(project.append(clips)),
      focusUs: project.durationUs,
    );
  }

  /// Adds [audios] after the last audio; the playhead stays.
  void appendAudios(List<Clip> audios) {
    if (audios.isEmpty || state.trim != null) return;
    state = EditorState(
      history: state.history.commit(state.project.appendAudios(audios)),
    );
  }

  /// Adds [audio] at [startUs] of the timeline (see [AudioEdits.addAudioAt]).
  /// One history step. Does nothing while a trim is in progress.
  void addAudioAt(Clip audio, int startUs) {
    if (state.trim != null) return;
    state = EditorState(
      history: state.history.commit(state.project.addAudioAt(audio, startUs)),
    );
  }

  /// Adds [audio] at [startUs] (see [AudioEdits.addAudioAt]) and an
  /// overlay with [content] over the span where the audio lands, cut to the
  /// video's end; selects the overlay and returns its id. One history step.
  /// Null, changing nothing, while a trim is in progress or when the audio
  /// would land at or past the video's end.
  String? addAudioWithOverlay(
    Clip audio,
    OverlayContent content, {
    required int startUs,
  }) {
    if (state.trim != null) return null;
    final withAudio = state.project.addAudioAt(audio, startUs);
    final placed = withAudio.audios.firstWhere((a) => a.id == audio.id);
    if (placed.timelineStartUs >= withAudio.durationUs) return null;
    final endUs = math.min(
      placed.timelineStartUs + placed.durationUs,
      withAudio.durationUs,
    );
    final id = newClipId();
    state = EditorState(
      history: state.history.commit(
        withAudio.addOverlay(
          content,
          startUs: placed.timelineStartUs,
          durationUs: endUs - placed.timelineStartUs,
          newId: () => id,
        ),
      ),
      selection: OverlaySelection(id),
    );
    return id;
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
