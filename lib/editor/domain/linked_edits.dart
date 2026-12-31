import 'audio_edits.dart';
import 'clip.dart';
import 'overlay.dart';
import 'overlay_edits.dart';
import 'project.dart';

/// Moves of an audio together with the overlays locked to it (see
/// [OverlayContent.lockedToAudio]): they shift by the same time, so what
/// they show stays in sync with what it plays. The parts split from a song
/// move as one with its locked lyrics. Trims never propagate.
extension LinkedEdits on Project {
  /// The overlays locked to audio [audioId] (or to a part split from it, or
  /// from which it was split: see [OverlayEdits.linkedTo]).
  Iterable<Overlay> lockedTo(String audioId) =>
      linkedTo(audioId).where((o) => o.content.lockedToAudio);

  /// Moves audio [audioId] like [AudioEdits.moveAudio]; with overlays
  /// locked to it, the parts split from it move the same, and those
  /// overlays with them (see [followLocked]). What the audio loses before 0
  /// they lose too.
  Project moveAudioWithLocked(String audioId, TimelineUs startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final audio = audios[index];
    final parts = lockedTo(audioId).isEmpty
        ? const <AudioClip>[]
        : audioParts(audios, audioId);
    // No further back than every part can go, so they all move the same.
    for (final part in parts) {
      final lowestUs =
          audio.timelineStartUs +
          AudioEdits.minStartUs(part.durationUs) -
          part.timelineStartUs;
      startUs = startUs.max(lowestUs);
    }
    var moved = moveAudio(audioId, startUs);
    if (identical(moved, this)) return this;
    // The part cut before 0 still moved: what plays at each time stays.
    final asked = AudioEdits.minStartUs(audio.durationUs).max(startUs);
    final landed = moved.audios[moved.indexOfAudio(audioId)];
    final deltaUs =
        landed.timelineStartUs -
        audio.timelineStartUs -
        (-asked).max(TimelineUs.zero);
    if (parts.isNotEmpty) {
      // The rest of the song, from the end it moves towards, so the parts
      // never push each other.
      final others = [
        for (final part in parts)
          if (part.id != audioId) part,
      ]..sort((a, b) => (a.timelineStartUs - b.timelineStartUs).us.sign);
      for (final part in deltaUs.isNegative ? others : others.reversed) {
        moved = moved.moveAudio(part.id, part.timelineStartUs + deltaUs);
      }
    }
    // Every part moved the same, even one cut before 0.
    return moved.followLocked(
      this,
      deltasUs: {audioId: deltaUs, for (final part in parts) part.id: deltaUs},
    );
  }

  /// After an edit from [before]: each overlay locked to an audio the edit
  /// moved without trimming it (of a split song, the part it starts over) (its source start stays; a push by another
  /// audio, a move) shifts as much as that audio, unless the edit already
  /// placed the overlay itself. [deltasUs] overrides the shift of an audio
  /// (one cut before 0 by a move). What would land before 0 is cut, what it
  /// shows staying at the same time.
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
      // The part of the song it starts over follows; the audio it was added
      // on otherwise.
      final parts = audioParts(before.audios, linked);
      if (parts.isEmpty) continue;
      final a =
          parts
              .where(
                (p) =>
                    overlay.startUs >= p.timelineStartUs &&
                    overlay.startUs < p.timelineStartUs + p.durationUs,
              )
              .firstOrNull ??
          parts.first;
      final to = indexOfAudio(a.id);
      if (to < 0) continue;
      final b = audios[to];
      final deltaUs =
          deltasUs[a.id] ??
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
