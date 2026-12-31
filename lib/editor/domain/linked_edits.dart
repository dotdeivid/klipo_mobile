import 'audio_edits.dart';
import 'clip.dart';
import 'overlay.dart';
import 'overlay_edits.dart';
import 'project.dart';

/// Moves of an audio together with the overlays locked to it (see
/// [OverlayContent.lockedToAudio]): they shift by the same time, so what
/// they show stays in sync with what it plays. Trims never propagate.
extension LinkedEdits on Project {
  /// The overlays locked to audio [audioId].
  Iterable<Overlay> lockedTo(String audioId) => overlays.where(
    (o) => o.content.lockedToAudio && o.content.linkedAudioId == audioId,
  );

  /// Moves audio [audioId] like [AudioEdits.moveAudio]; the overlays
  /// locked to it, and to each audio it pushes, shift with their audio.
  /// What the audio loses before 0 they lose too.
  Project moveAudioWithLocked(String audioId, TimelineUs startUs) {
    final moved = moveAudio(audioId, startUs);
    if (identical(moved, this)) return this;
    var result = moved;
    for (final audio in moved.audios) {
      final index = indexOfAudio(audio.id);
      if (index < 0) continue;
      final before = audios[index];
      var deltaUs = audio.timelineStartUs - before.timelineStartUs;
      if (audio.id == audioId) {
        // The part cut before 0 still moved: what plays at each time stays.
        final asked = AudioEdits.minStartUs(before.durationUs).max(startUs);
        deltaUs -= (-asked).max(TimelineUs.zero);
      }
      if (deltaUs != TimelineUs.zero) {
        result = result._shiftLocked(audio.id, deltaUs);
      }
    }
    return result;
  }

  /// Moves overlay [id] to [startUs] like [OverlayEdits.moveOverlay]; when
  /// it is locked to an audio, that audio moves the same (see
  /// [moveAudioWithLocked]) and takes it along.
  Project moveOverlayWithLocked(String id, TimelineUs startUs) {
    final overlay = findOverlay(id);
    final audioId = overlay?.content.lockedToAudio ?? false
        ? overlay!.content.linkedAudioId
        : null;
    final index = audioId == null ? -1 : indexOfAudio(audioId);
    if (index < 0) return moveOverlay(id, startUs);
    final audio = audios[index];
    final deltaUs = startUs.max(TimelineUs.zero) - overlay!.startUs;
    return moveAudioWithLocked(audio.id, audio.timelineStartUs + deltaUs);
  }

  /// Locks or unlocks overlay [id] to its audio.
  Project setLockedToAudio(String id, bool locked) => updateOverlay(
    id,
    (o) => o.copyWith(content: o.content.withLockedToAudio(locked)),
  );

  Project _shiftLocked(String audioId, TimelineUs deltaUs) {
    var result = this;
    for (final overlay in lockedTo(audioId)) {
      final startUs = overlay.startUs + deltaUs;
      final endUs = overlay.endUs + deltaUs;
      result = startUs.isNegative && endUs > minOverlayDuration
          // Like its audio, it loses what would hang before 0; what it
          // shows stays at the same time.
          ? result.updateOverlay(
              overlay.id,
              (o) => o.copyWith(
                startUs: TimelineUs.zero,
                durationUs: endUs,
                content: o.content.advancedBy(-startUs),
                motion: o.motion.fittedTo(endUs.us),
              ),
            )
          : result.moveOverlay(overlay.id, startUs);
    }
    return result;
  }
}
