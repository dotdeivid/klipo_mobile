import 'dart:math' as math;

import 'clip.dart';
import 'clip_trim_edits.dart';
import 'lyrics_clock.dart';
import 'overlay.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Edits of the clip strip: remove, duplicate, freeze, relink, reorder and
/// append.
extension StructureEdits on Project {
  /// Removes a clip or an audio. The following clips move back, leaving no
  /// gap; the audios stay where they are, leaving a silent gap. The last
  /// remaining clip cannot be removed; audios always can. Lyrics that
  /// followed a removed audio keep their sync: they follow a part split from
  /// it if one is left, otherwise they keep the song time they were at.
  Project remove(String clipId) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    if (!slot.isAudio && clips.length == 1) return this;
    final remaining = [
      ...slot.track.take(slot.index),
      ...slot.track.skip(slot.index + 1),
    ];
    return slot.isAudio
        ? copyWith(audios: remaining, overlays: _relinkLyrics(clipId))
        // The clip before it now meets another one: its transition goes.
        : copyWith(clips: _withoutTransitionAt(remaining, slot.index - 1));
  }

  /// [overlays] with the lyrics linked to audio [removedId] moved to a part
  /// split from it, or unlinked at the song time they had.
  List<Overlay> _relinkLyrics(String removedId) => [
    for (final overlay in overlays)
      if (overlay.content case final LyricsContent lyrics
          when lyrics.audioId == removedId)
        overlay.copyWith(content: _relinked(overlay, lyrics, removedId))
      else
        overlay,
  ];

  LyricsContent _relinked(
    Overlay overlay,
    LyricsContent lyrics,
    String removedId,
  ) {
    final clock = LyricsClock.of(overlay, lyrics, audios);
    final part = clock.parts.where((p) => p.id != removedId).firstOrNull;
    return part != null
        ? lyrics.copyWith(audioId: part.id)
        : lyrics.unlinked(clock.songAt(overlay.startUs));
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
    // The copy goes on to the next clip with the transition; the original
    // now meets its copy with a plain cut.
    final edited = _withoutTransitionAt(
      _duplicateIn(slot.track, slot.index, newId),
      slot.index,
    );
    return slot.isAudio ? copyWith(audios: edited) : copyWith(clips: edited);
  }

  /// Holds the frame under [positionUs] as a picture of [frameUri] (the
  /// frame as saved, upright and whole) lasting [defaultImageDurationUs]. The
  /// video clip there is split and the picture goes between its halves; at
  /// its very start or end, where there is nothing to split, the picture
  /// goes before or after it. The picture takes the clip's placement,
  /// filter and adjustments, and the transition out of the clip when it goes after it.
  /// Unchanged for a picture or a position without a clip.
  Project freezeAt(
    int positionUs,
    String frameUri, {
    String? stillId,
    String Function() newId = newClipId,
  }) {
    final location = locate(positionUs);
    if (location == null) return this;
    final clip = clips[location.clipIndex];
    if (clip.isImage) return this;
    var still = Clip(
      id: stillId ?? newId(),
      sourceUri: frameUri,
      sourceDurationUs: maxImageDurationUs,
      sourceAspectRatio: clip.sourceAspectRatio,
      startUs: 0,
      endUs: defaultImageDurationUs,
      isImage: true,
      transform: clip.transform,
      filter: clip.filter,
      adjust: clip.adjust,
    );
    final split = splitAt(positionUs, newId: newId);
    final int at;
    final Project base;
    if (!identical(split, this)) {
      // The first half now meets the picture with a plain cut.
      base = split;
      at = location.clipIndex + 1;
    } else if (location.offsetUs * 2 < clip.durationUs) {
      base = this;
      at = location.clipIndex;
    } else {
      // The picture is the one that now hands over to the next clip.
      still = still.copyWith(transition: clip.transition);
      base = copyWith(
        clips: [
          ...clips.take(location.clipIndex),
          clip.copyWith(clearTransition: true),
          ...clips.skip(location.clipIndex + 1),
        ],
      );
      at = location.clipIndex + 1;
    }
    return base.copyWith(
      clips: [...base.clips.take(at), still, ...base.clips.skip(at)],
    );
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
      );
    } else {
      final speed = old.isImage || source.isImage ? 1.0 : old.speed.base;
      // Source time that fills the clip's length at that speed.
      final wantedUs = math.min(
        old.curve.hasRamps && speed == old.speed.base
            ? old.sourceSpanUs
            : (old.durationUs * speed).round(),
        source.sourceDurationUs,
      );
      final fromUs = !old.isImage && !source.isImage ? old.startUs : 0;
      final startUs = fromUs + wantedUs <= source.sourceDurationUs ? fromUs : 0;
      replaced = source.copyWith(
        startUs: startUs,
        endUs: startUs + wantedUs,
        speed: old.speed.copyWith(
          base: speed,
          rampInUs: speed == old.speed.base ? old.speed.rampInUs : 0,
          rampOutUs: speed == old.speed.base ? old.speed.rampOutUs : 0,
        ),
      );
    }
    final edited = replaced.copyWith(
      id: old.id,
      transform: old.transform,
      volume: old.volume,
      fades: old.fades,
      filter: old.filter,
      adjust: old.adjust,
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
    // Every junction the move touches is plain again: the clip's own, and
    // those of the clips that were and are now before it.
    final moved = [
      ...rest.take(target),
      clips[index].copyWith(clearTransition: true),
      ...rest.skip(target),
    ];
    return copyWith(
      clips: _withoutTransitionAt(
        _withoutTransitionAt(moved, target - 1),
        index - 1 < target ? index - 1 : index,
      ),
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

/// [track] with the transition of the clip at [index] removed; unchanged when
/// [index] is out of range.
List<Clip> _withoutTransitionAt(List<Clip> track, int index) {
  if (index < 0 || index >= track.length) return track;
  return [
    ...track.take(index),
    track[index].copyWith(clearTransition: true),
    ...track.skip(index + 1),
  ];
}
