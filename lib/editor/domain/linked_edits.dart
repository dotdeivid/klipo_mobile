import 'audio_edits.dart';
import 'clip.dart';
import 'overlay.dart';
import 'overlay_edits.dart';
import 'project.dart';

/// Moves of an audio together with the overlays locked to it (see
/// [OverlayContent.lockedToAudio]): they shift by the same time, so what
/// they show stays in sync with what it plays. A video clip takes its locked
/// lyrics along the same way when it moves. Each overlay follows only its own
/// audio or clip: a split leaves the cut piece free (see
/// [ClipTrimEdits.splitAt]). Trims never propagate.
extension LinkedEdits on Project {
  /// The overlays locked to audio [audioId] (see [OverlayEdits.linkedTo]).
  Iterable<Overlay> lockedTo(String audioId) =>
      linkedTo(audioId).where((o) => o.content.lockedToAudio);

  /// Moves audio [audioId] like [AudioEdits.moveAudio], and the overlays
  /// locked to it with it (see [followLocked]). What the audio loses before
  /// 0 they lose too.
  Project moveAudioWithLocked(String audioId, TimelineUs startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final audio = audios[index];
    final moved = moveAudio(audioId, startUs);
    if (identical(moved, this)) return this;
    // The part cut before 0 still moved: what plays at each time stays.
    final asked = AudioEdits.minStartUs(audio.durationUs).max(startUs);
    final landed = moved.audios[moved.indexOfAudio(audioId)];
    final deltaUs =
        landed.timelineStartUs -
        audio.timelineStartUs -
        (-asked).max(TimelineUs.zero);
    return moved.followLocked(this, deltasUs: {audioId: deltaUs});
  }

  /// Overlay [overlayId] (lyrics, captions) following sound [soundId] (an
  /// audio or a video clip), locked to it and placed over it (see
  /// [OverlayEdits.syncLinkedOverlays]); other overlays stay where they are,
  /// even if it lands over them. A piece split from lyrics of that sound
  /// moves with its run, so the pieces keep their cuts and never stack.
  /// Unchanged when the overlay cannot follow a sound or there is no such
  /// sound.
  Project syncOverlayTo(String overlayId, String soundId) {
    final overlay = findOverlay(overlayId);
    if (overlay == null ||
        !overlay.content.canLinkAudio ||
        soundOf(soundId) == null) {
      return this;
    }
    return updateOverlay(
      overlayId,
      (o) => o.copyWith(
        content: o.content.withLinkedAudio(soundId).withLockedToAudio(true),
      ),
    ).syncLinkedOverlays(
      soundId,
      only: overlayId,
      withRun: overlay.content.linkedAudioId == soundId,
    );
  }

  /// After an edit from [before]: each overlay locked to an audio or video
  /// clip the edit moved without trimming its start (a push by another
  /// audio, a move, a clip before it changing length) shifts as much, unless
  /// the edit already placed the overlay itself. [deltasUs] overrides the
  /// shift of an audio (one cut before 0 by a move). What would land before
  /// 0 is cut, what it shows staying at the same time.
  Project followLocked(
    Project before, {
    Map<String, TimelineUs> deltasUs = const {},
  }) {
    var result = this;
    for (final overlay in overlays) {
      final linked = overlay.content.lockedToAudio
          ? overlay.content.linkedAudioId
          : null;
      final was = before.findOverlay(overlay.id);
      if (linked == null || was == null || overlay != was) continue;
      final a = before.soundOf(linked);
      final b = soundOf(linked);
      if (a == null || b == null) continue;
      final deltaUs =
          deltasUs[linked] ??
          (a.startUs == b.startUs
              ? b.timelineStartUs - a.timelineStartUs
              : TimelineUs.zero);
      if (deltaUs == TimelineUs.zero) continue;
      result = result.updateOverlay(overlay.id, (o) => _shifted(o, deltaUs));
    }
    return identical(result, this) ? this : result;
  }

  /// Moves overlay [id] to [startUs] like [OverlayEdits.moveOverlay]; when
  /// it is locked to an audio, that audio moves the same (see
  /// [moveAudioWithLocked]) and takes it along.
  Project moveOverlayWithLocked(String id, TimelineUs startUs) {
    final overlay = findOverlay(id);
    final audioId = overlay?.content.lockedToAudio ?? false
        ? overlay!.content.linkedAudioId
        : null;
    // Locked to a video clip: it goes where the clip goes.
    if (audioId != null && indexOfClip(audioId) >= 0) return this;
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

  static Overlay _shifted(Overlay overlay, TimelineUs deltaUs) {
    final startUs = overlay.startUs + deltaUs;
    if (!startUs.isNegative) return overlay.copyWith(startUs: startUs);
    // Like its audio, it loses what would hang before 0 (keeping at least
    // its shortest length); what it shows stays at the same time.
    final durationUs = (overlay.endUs + deltaUs).max(minOverlayDuration);
    return overlay.copyWith(
      startUs: TimelineUs.zero,
      durationUs: durationUs,
      content: overlay.content.advancedBy(-startUs),
      motion: overlay.motion.fittedTo(durationUs.us),
    );
  }
}
