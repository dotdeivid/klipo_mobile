import 'dart:math' as math;

import 'clip.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Edits of the clip strip: remove, duplicate, relink, reorder and append.
extension StructureEdits on Project {
  /// Removes a clip or an audio. The following clips move back, leaving no
  /// gap; the audios stay where they are, leaving a silent gap. The last
  /// remaining clip cannot be removed; audios always can.
  Project remove(String clipId) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    if (!slot.isAudio && clips.length == 1) return this;
    final remaining = [
      ...slot.track.take(slot.index),
      ...slot.track.skip(slot.index + 1),
    ];
    return slot.isAudio
        ? copyWith(audios: remaining)
        : copyWith(clips: remaining);
  }

  /// Places a copy of clip or audio [clipId] right after it. The audios it
  /// lands on move right just as needed.
  Project duplicate(String clipId, {String Function() newId = newClipId}) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    if (slot.isAudio) {
      final original = audios[slot.index];
      final copy = original.copyWith(
        id: newId(),
        timelineStartUs: original.timelineStartUs + original.durationUs,
      );
      return copyWith(audios: placeAudio(audios, copy, relocate: false));
    }
    final edited = _duplicateIn(slot.track, slot.index, newId);
    return slot.isAudio ? copyWith(audios: edited) : copyWith(clips: edited);
  }

  /// Points clip or audio [clipId] at another file, [source] as just
  /// imported (a whole video, picture or sound), keeping its place, its
  /// placement on the canvas, volume and fades and, between videos, its
  /// speed. Used to relink a file that was moved or deleted.
  ///
  /// A video of the same length is taken as the same file and keeps the
  /// exact trim. Otherwise the clip keeps its length on the timeline,
  /// from the same point of the new video when it is long enough or from
  /// its start, and is shorter when the new source is.
  Project replaceSource(String clipId, Clip source) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final track = slot.track;
    final index = slot.index;
    final old = track[index];
    final sameFile =
        !old.isImage &&
        !source.isImage &&
        source.sourceDurationUs == old.sourceDurationUs;
    final Clip replaced;
    if (sameFile) {
      replaced = source.copyWith(
        startUs: old.startUs,
        endUs: old.endUs,
        limitStartUs: old.limitStartUs,
        limitEndUs: old.limitEndUs,
        speed: old.speed,
        speedRampInUs: old.speedRampInUs,
        speedRampInSpeed: old.speedRampInSpeed,
        speedRampInStartSpeed: old.speedRampInStartSpeed,
        speedRampOutUs: old.speedRampOutUs,
        speedRampOutSpeed: old.speedRampOutSpeed,
      );
    } else {
      final speed = old.isImage || source.isImage ? 1.0 : old.speed;
      // Source time that fills the clip's length at that speed.
      final wantedUs = math.min(
        old.curve.hasRamps && speed == old.speed
            ? old.sourceSpanUs
            : (old.durationUs * speed).round(),
        source.sourceDurationUs,
      );
      final fromUs = !old.isImage && !source.isImage ? old.startUs : 0;
      final startUs = fromUs + wantedUs <= source.sourceDurationUs ? fromUs : 0;
      replaced = source.copyWith(
        startUs: startUs,
        endUs: startUs + wantedUs,
        speed: speed,
        speedRampInUs: speed == old.speed ? old.speedRampInUs : 0,
        speedRampInSpeed: old.speedRampInSpeed,
        speedRampInStartSpeed: old.speedRampInStartSpeed,
        speedRampOutUs: speed == old.speed ? old.speedRampOutUs : 0,
        speedRampOutSpeed: old.speedRampOutSpeed,
      );
    }
    final edited = replaced.copyWith(
      id: old.id,
      transform: old.transform,
      volume: old.volume,
      fadeInUs: old.fadeInUs,
      fadeOutUs: old.fadeOutUs,
    );
    if (slot.isAudio) {
      // Keeps its start; a longer piece pushes the following audios.
      final placed = edited.copyWith(timelineStartUs: old.timelineStartUs);
      final rest = [...track.take(index), ...track.skip(index + 1)];
      return copyWith(audios: placeAudio(rest, placed, relocate: false));
    }
    return copyWith(
      clips: [...track.take(index), edited, ...track.skip(index + 1)],
    );
  }

  /// Moves video clip [clipId] to position [toIndex] of the strip (an index
  /// of the strip without the clip). Out-of-range indexes are clamped.
  Project moveClip(String clipId, int toIndex) {
    final index = indexOfClip(clipId);
    if (index < 0) return this;
    final rest = [...clips.take(index), ...clips.skip(index + 1)];
    final target = toIndex.clamp(0, rest.length);
    if (target == index) return this;
    return copyWith(
      clips: [...rest.take(target), clips[index], ...rest.skip(target)],
    );
  }

  /// Adds [newClips] after the last clip.
  Project append(List<Clip> newClips) =>
      copyWith(clips: [...clips, ...newClips]);
}

/// [track] with a copy of the item at [index] right after it.
List<Clip> _duplicateIn(List<Clip> track, int index, String Function() newId) {
  final copy = track[index].copyWith(id: newId());
  return [...track.take(index + 1), copy, ...track.skip(index + 1)];
}
