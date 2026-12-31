import '../../domain/clip.dart';
import '../../domain/project_edits.dart';
import '../editor_state.dart';
import 'edit_commands.dart';

/// Edits of the audio row.
class AudioCommands extends EditCommands {
  AudioCommands(super.store);

  /// Moves audio [audioId] to start at [startUs], with the overlays locked
  /// to it (see [LinkedEdits.moveAudioWithLocked]); it stays selected. One
  /// history step.
  void moveAudio(String audioId, TimelineUs startUs) => commitKeepingSelection(
    state.project.moveAudioWithLocked(audioId, startUs),
  );

  /// Locks the overlays of audio [audioId] to it, or unlocks them (see
  /// [OverlayContent.lockedToAudio]). One history step.
  void setLinkedLocked(String audioId, bool locked) {
    var project = state.project;
    for (final overlay in project.overlays) {
      if (overlay.content.linkedAudioId == audioId) {
        project = project.setLockedToAudio(overlay.id, locked);
      }
    }
    commitKeepingSelection(project);
  }

  /// Places the overlays of audio [audioId] (its lyrics, its captions) over
  /// its span (see [OverlayEdits.syncLinkedOverlays]); it stays selected.
  /// One history step, none when they already are.
  void syncLinked(String audioId) =>
      commitKeepingSelection(state.project.syncLinkedOverlays(audioId));

  /// Sets the volume of audio [audioId]; 0 silences it. One history step.
  void setVolume(String audioId, double volume) {
    if (!_has(audioId)) return;
    commitKeepingSelection(state.project.setVolume(audioId, volume));
  }

  /// Sets the fades of audio [audioId] (see [ProjectEdits.setFades]).
  void setFades(String audioId, {int? fadeInUs, int? fadeOutUs}) {
    if (!_has(audioId)) return;
    commitKeepingSelection(
      state.project.setFades(audioId, fadeInUs: fadeInUs, fadeOutUs: fadeOutUs),
    );
  }

  /// Removes the fade at one end of audio [audioId], the start when
  /// [atStart]; an audio has no zoom or speed ramp. One history step.
  void clearEdgeEffects(String audioId, {required bool atStart}) {
    if (!_has(audioId)) return;
    commitKeepingSelection(
      atStart
          ? state.project.setFades(audioId, fadeInUs: 0)
          : state.project.setFades(audioId, fadeOutUs: 0),
    );
  }

  bool _has(String audioId) => state.project.audios.any((a) => a.id == audioId);

  /// Adds [audios] after the last audio; the playhead stays.
  void appendAudios(List<AudioClip> audios) {
    if (audios.isEmpty || state.trim != null) return;
    state = EditorState(
      history: state.history.commit(
        settled(state.project.appendAudios(audios)),
      ),
    );
  }

  /// Adds [audio] at [startUs] of the timeline (see [AudioEdits.addAudioAt]).
  /// One history step. Does nothing while a trim is in progress.
  void addAudioAt(AudioClip audio, TimelineUs startUs) {
    if (state.trim != null) return;
    state = EditorState(
      history: state.history.commit(
        settled(state.project.addAudioAt(audio, startUs)),
      ),
    );
  }

  /// Adds [audio] at [startUs] (see [AudioEdits.addAudioAt]) and an
  /// overlay with [content] over the whole span where the audio lands (what
  /// passes the video's end is not exported); selects the overlay and returns its id. One history step.
  /// Null, changing nothing, while a trim is in progress or when the audio
  /// would land at or past the video's end.
  String? addAudioWithOverlay(
    AudioClip audio,
    OverlayContent content, {
    required TimelineUs startUs,
  }) {
    if (state.trim != null) return null;
    final withAudio = state.project.addAudioAt(audio, startUs);
    final placed = withAudio.audios.firstWhere((a) => a.id == audio.id);
    if (placed.timelineStartUs >= withAudio.durationUs) return null;
    final id = newClipId();
    state = EditorState(
      history: state.history.commit(
        settled(
          withAudio.addOverlay(
            content,
            startUs: placed.timelineStartUs,
            durationUs: placed.durationUs,
            newId: () => id,
          ),
        ),
      ),
      selection: OverlaySelection(id),
    );
    return id;
  }
}
