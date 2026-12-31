import '../../domain/canvas_format.dart';
import '../../domain/clip.dart';
import '../../domain/clip_transform.dart';
import '../../domain/project_edits.dart';
import '../editor_state.dart';
import 'edit_commands.dart';

/// Edits of the video strip and of what applies to a clip, audio or the
/// whole project: split, delete, effects, order, canvas.
class ClipCommands extends EditCommands {
  ClipCommands(super.store);

  /// Splits the clip under [positionUs], or the audio there when an audio
  /// is selected. Returns false when it cannot.
  bool splitAt(TimelineUs positionUs) {
    if (state.trim != null) return false;
    final project = state.project;
    final selected = state.selectedClipId;
    if (state.overlaySelected) {
      final split = project.splitOverlayAt(selected!, positionUs);
      if (identical(split, project)) return false;
      state = EditorState(
        history: state.history.commit(settled(split)),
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
      history: state.history.commit(settled(split)),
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
      history: state.history.commit(settled(edited)),
      selection: VideoSelection(stillId),
      focusUs: edited.clipStartUs(edited.indexOfClip(stillId)),
    );
    return true;
  }

  /// Deletes the selected clip. The playhead stays on the frame it shows,
  /// or moves to where the clip started if it was inside the clip.
  /// Deleting an audio leaves the playhead where it is.
  void deleteSelected({required TimelineUs playheadUs}) {
    final clipId = state.selectedClipId;
    if (!state.canDelete || clipId == null) return;
    final project = state.project;
    if (state.overlaySelected) {
      state = EditorState(
        history: state.history.commit(settled(project.removeOverlay(clipId))),
      );
      return;
    }
    if (state.audioSelected) {
      state = EditorState(
        history: state.history.commit(settled(project.remove(clipId))),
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
      history: state.history.commit(settled(remaining)),
      focusUs: focusUs.clamp(TimelineUs.zero, remaining.durationUs),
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
      history: state.history.commit(
        settled(project.setTransform(clipId, transform)),
      ),
      selection: state.selection,
    );
  }

  /// Sets the volume of clip [clipId]; 0 silences it. One history step.
  /// Audios go through [AudioCommands.setVolume].
  void setVolume(String clipId, double volume) {
    if (state.project.indexOfClip(clipId) < 0) return;
    commitKeepingSelection(state.project.setVolume(clipId, volume));
  }

  /// Sets the color filter of video clip [clipId], or of every video clip
  /// when null; a null [filter] removes it. One history step.
  void setFilter(String? clipId, String? filter) => commitKeepingSelection(
    clipId == null
        ? state.project.setFilterOfAll(filter)
        : state.project.setFilter(clipId, filter),
  );

  /// Sets the color adjustments of video clip [clipId], or of every video clip
  /// when null. One history step.
  void setAdjust(String? clipId, ClipAdjust adjust) => commitKeepingSelection(
    clipId == null
        ? state.project.setAdjustOfAll(adjust)
        : state.project.setAdjust(clipId, adjust),
  );

  /// Sets the transition of video clip [clipId] into the next one; null
  /// removes it (see [ProjectEdits.setTransition]). One history step.
  void setTransition(String clipId, ClipTransition? transition) =>
      commitKeepingSelection(state.project.setTransition(clipId, transition));

  /// Sets the fades of clip [clipId] (see [ProjectEdits.setFades]). Audios go
  /// through [AudioCommands.setFades].
  void setFades(String clipId, {int? fadeInUs, int? fadeOutUs}) {
    if (state.project.indexOfClip(clipId) < 0) return;
    commitKeepingSelection(
      state.project.setFades(clipId, fadeInUs: fadeInUs, fadeOutUs: fadeOutUs),
    );
  }

  /// Sets the zoom at the ends of clip [clipId] (see [ProjectEdits.setZoom]).
  void setZoom(
    String clipId, {
    int? inUs,
    double? inScale,
    int? outUs,
    double? outScale,
  }) => commitKeepingSelection(
    state.project.setZoom(
      clipId,
      inUs: inUs,
      inScale: inScale,
      outUs: outUs,
      outScale: outScale,
    ),
  );

  /// Removes the fade, zoom and speed ramp at one end of clip [clipId], the
  /// start when [atStart]. One history step.
  void clearEdgeEffects(String clipId, {required bool atStart}) {
    final project = state.project;
    if (project.indexOfClip(clipId) < 0) return;
    commitKeepingSelection(
      atStart
          ? project
                .setFades(clipId, fadeInUs: 0)
                .setZoom(clipId, inUs: 0)
                .setSpeedRamps(clipId, inUs: 0)
          : project
                .setFades(clipId, fadeOutUs: 0)
                .setZoom(clipId, outUs: 0)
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
  }) => commitKeepingSelection(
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
  void setSpeed(
    String? clipId,
    double speed, {
    required TimelineUs playheadUs,
  }) {
    if (state.trim != null) return;
    final project = state.project;
    final edited = clipId == null
        ? project.setSpeedOfAll(speed)
        : project.setSpeed(clipId, speed);
    if (identical(edited, project)) return;
    final anchor = project.sourceAt(playheadUs);
    state = EditorState(
      history: state.history.commit(settled(edited)),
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
      history: state.history.commit(settled(edited)),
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
      history: state.history.commit(settled(edited)),
      selection: VideoSelection(clipId),
      focusUs: edited.clipStartUs(edited.indexOfClip(clipId)),
    );
  }

  /// Points the selected clip or audio at [source] (see
  /// [ProjectEdits.replaceSource]). One history step.
  void replaceSelected(Clip source) {
    if (state.trim != null) return;
    final clipId = state.selectedClipId;
    if (clipId == null) return;
    commitKeepingSelection(state.project.replaceSource(clipId, source));
  }

  /// Silences or restores the sound of every video.
  void toggleVideoMuted() => commitKeepingSelection(
    state.project.copyWith(videoMuted: !state.project.videoMuted),
  );

  /// Changes the shape of the canvas; one history step, none when unchanged.
  void setCanvas(CanvasFormat canvas) =>
      commitKeepingSelection(state.project.copyWith(canvas: canvas));

  /// Adds [clips] at the end and moves the playhead to the first of them.
  void append(List<VisualClip> clips) {
    if (clips.isEmpty || state.trim != null) return;
    final project = state.project;
    state = EditorState(
      history: state.history.commit(settled(project.append(clips))),
      focusUs: project.durationUs,
    );
  }
}
