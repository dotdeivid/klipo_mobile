import 'audio_edits.dart';
import 'clip.dart';
import 'clip_trim_edits.dart';
import 'overlay.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Edits of the clip strip: remove, duplicate, freeze, relink, reorder and
/// append.
extension StructureEdits on Project {
  /// Removes a clip or an audio. The following clips move back, leaving no
  /// gap; the audios stay where they are, leaving a silent gap. The last
  /// remaining clip cannot be removed; audios always can. Overlays
  /// synced to a removed audio or video clip keep their sync as their
  /// content decides (see [OverlayContent.withAudioRemoved]).
  Project remove(String clipId) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    if (!slot.isAudio && clips.length == 1) return this;
    if (slot.isAudio) {
      return copyWith(
        audios: [...audios.take(slot.index), ...audios.skip(slot.index + 1)],
        overlays: _withAudioRemoved(clipId),
      );
    }
    final remaining = [
      ...clips.take(slot.index),
      ...clips.skip(slot.index + 1),
    ];
    // The clip before it now meets another one: its transition goes.
    return copyWith(
      clips: _withoutTransitionAt(remaining, slot.index - 1),
      overlays: _withAudioRemoved(clipId),
    );
  }

  /// [overlays] with their content adjusted to the removal of audio
  /// [removedId].
  List<Overlay> _withAudioRemoved(String removedId) {
    final sounds = followableSounds;
    return [
      for (final overlay in overlays)
        overlay.copyWith(
          content: overlay.content.withAudioRemoved(overlay, removedId, sounds),
        ),
    ];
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
      _duplicateIn(clips, slot.index, newId),
      slot.index,
    );
    return copyWith(clips: edited);
  }

  /// Holds the frame under [positionUs] as a picture of [frameUri] (the
  /// frame as saved, upright and whole) lasting [defaultImageDuration]. The
  /// video clip there is split and the picture goes between its halves; at
  /// its very start or end, where there is nothing to split, the picture
  /// goes before or after it. The picture takes the clip's placement,
  /// filter and adjustments, and the transition out of the clip when it goes after it.
  /// Unchanged for a picture or a position without a clip.
  Project freezeAt(
    TimelineUs positionUs,
    String frameUri, {
    String? stillId,
    String Function() newId = newClipId,
  }) {
    final location = locate(positionUs);
    if (location == null) return this;
    final clip = clips[location.clipIndex];
    if (clip.isImage) return this;
    var still = VisualClip(
      id: stillId ?? newId(),
      sourceUri: frameUri,
      sourceDurationUs: maxImageDuration,
      sourceAspectRatio: clip.sourceAspectRatio,
      startUs: SourceUs.zero,
      endUs: defaultImageDuration,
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
    } else if (location.offsetUs.us * 2 < clip.durationUs.us) {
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
  /// placement on the canvas, volume, fades, look and transition and,
  /// between videos, its speed. Used to relink a file that was moved or
  /// deleted.
  ///
  /// A video of the same length is taken as the same file and keeps the
  /// exact trim. Otherwise the clip keeps its length on the timeline,
  /// from the same point of the new video when it is long enough or from
  /// its start, and is shorter when the new source is.
  Project replaceSource(String clipId, Clip source) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final index = slot.index;
    final old = slot.track[index];
    final relinked = _relinkedRange(old, source);
    switch ((old, relinked)) {
      case (final VisualClip old, final VisualClip relinked):
        final edited = relinked.copyWith(
          id: old.id,
          transform: old.transform,
          volume: old.volume,
          fades: old.fades,
          zoom: old.zoom,
          filter: old.filter,
          adjust: old.adjust,
          // Played only as far as it fits (see ProjectQueries).
          transition: old.transition,
        );
        return copyWith(
          clips: [...clips.take(index), edited, ...clips.skip(index + 1)],
        );
      case (final AudioClip old, final AudioClip relinked):
        // Keeps its start; a longer piece pushes the following audios.
        final placed = relinked.copyWith(
          id: old.id,
          volume: old.volume,
          fades: old.fades,
          timelineStartUs: old.timelineStartUs,
        );
        final rest = [...audios.take(index), ...audios.skip(index + 1)];
        return copyWith(audios: placeAudio(rest, placed, relocate: false));
      default:
        // A picture or video cannot take the place of a sound, nor the reverse.
        return this;
    }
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
  Project append(List<VisualClip> newClips) =>
      copyWith(clips: [...clips, ...newClips]);
}

/// [source] with the trim and speed it takes when it replaces [old].
Clip _relinkedRange(Clip old, Clip source) {
  final sameFile =
      !isStillImage(old) &&
      !isStillImage(source) &&
      source.sourceDurationUs == old.sourceDurationUs;
  if (sameFile) {
    return source.copyWith(
      startUs: old.startUs,
      endUs: old.endUs,
      limitStartUs: old.limitStartUs,
      limitEndUs: old.limitEndUs,
      speed: old.speed,
    );
  }
  final speed = isStillImage(old) || isStillImage(source)
      ? 1.0
      : old.speed.base;
  // Source time that fills the clip's length at that speed.
  final wanted =
      (old.curve.hasRamps && speed == old.speed.base
              ? old.sourceSpanUs
              : SourceUs((old.durationUs.us * speed).round()))
          .min(source.sourceDurationUs);
  final from = !isStillImage(old) && !isStillImage(source)
      ? old.startUs
      : SourceUs.zero;
  final startUs = from + wanted <= source.sourceDurationUs
      ? from
      : SourceUs.zero;
  return source.copyWith(
    startUs: startUs,
    endUs: startUs + wanted,
    // Another speed (a still image) drops the ramps, fades included.
    speed: speed == old.speed.base ? old.speed : ClipSpeed(base: speed),
  );
}

/// [track] with a copy of the item at [index] right after it.
List<VisualClip> _duplicateIn(
  List<VisualClip> track,
  int index,
  String Function() newId,
) {
  final copy = track[index].copyWith(id: newId());
  return [...track.take(index + 1), copy, ...track.skip(index + 1)];
}

/// [track] with the transition of the clip at [index] removed; unchanged when
/// [index] is out of range.
List<VisualClip> _withoutTransitionAt(List<VisualClip> track, int index) {
  if (index < 0 || index >= track.length) return track;
  return [
    ...track.take(index),
    track[index].copyWith(clearTransition: true),
    ...track.skip(index + 1),
  ];
}
