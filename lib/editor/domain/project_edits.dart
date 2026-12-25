import 'dart:math' as math;

import 'clip.dart';
import 'clip_transform.dart';
import 'overlay_edits.dart';
import 'project.dart';
import 'project_queries.dart';
import 'speed_curve.dart';

export 'overlay.dart';
export 'overlay_edits.dart';
export 'project_queries.dart';

/// Shortest clip an edit may produce.
const minClipDurationUs = 100000;

/// Non-destructive edits. Each returns a new [Project], or the same instance
/// when the edit does not apply (unknown clip, nothing to change, invalid cut).
extension ProjectEdits on Project {
  /// Moves the start of a clip or audio to [startUs] of its source. Inward trims, outward
  /// recovers trimmed media down to the clip's [Clip.limitStartUs].
  ///
  /// An audio keeps its right end in place: its timeline start moves with the
  /// trim, never before the previous audio's end nor 0.
  ///
  /// For an overlay, [startUs] is a timeline position (see
  /// [OverlayEdits.trimOverlayStart]).
  Project trimStart(String clipId, int startUs) {
    if (isOverlay(clipId)) return trimOverlayStart(clipId, startUs);
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final audioIndex = slot.isAudio ? slot.index : -1;
    return _replace(clipId, (clip) {
      final maxStartUs = clip.endUs - _minSpanUs(clip);
      var minStartUs = clip.limitStartUs;
      if (audioIndex >= 0) {
        // Source time recoverable before the piece bumps into its neighbour.
        final roomUs = clip.timelineStartUs - _audioFloorUs(audioIndex);
        minStartUs = math.max(
          minStartUs,
          clip.startUs - clip.sourceOffset(roomUs),
        );
      }
      if (maxStartUs < minStartUs) return clip;
      final trimmed = clip.copyWith(
        startUs: startUs.clamp(minStartUs, maxStartUs),
      );
      return audioIndex < 0
          ? trimmed
          : trimmed.copyWith(
              timelineStartUs:
                  clip.timelineStartUs + clip.durationUs - trimmed.durationUs,
            );
    });
  }

  /// Moves the end of a clip or audio to [endUs] of its source, up to
  /// [Clip.limitEndUs]. An audio never grows past the next audio's start.
  /// For an overlay, [endUs] is a timeline position.
  Project trimEnd(String clipId, int endUs) {
    if (isOverlay(clipId)) return trimOverlayEnd(clipId, endUs);
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final audioIndex = slot.isAudio ? slot.index : -1;
    return _replace(clipId, (clip) {
      final minEndUs = clip.startUs + _minSpanUs(clip);
      var maxEndUs = clip.limitEndUs;
      final ceilingUs = audioIndex < 0 ? null : _audioCeilingUs(audioIndex);
      if (ceilingUs != null) {
        maxEndUs = math.min(
          maxEndUs,
          clip.startUs + clip.sourceOffset(ceilingUs - clip.timelineStartUs),
        );
      }
      if (minEndUs > maxEndUs) return clip;
      return clip.copyWith(endUs: endUs.clamp(minEndUs, maxEndUs));
    });
  }

  /// Timeline limits of audio [index] while it is trimmed: it may not start
  /// before the previous audio's end (or 0), nor end after the next one's
  /// start (null when it is the last).
  ({int floorUs, int? ceilingUs}) audioTrimLimits(int index) =>
      (floorUs: _audioFloorUs(index), ceilingUs: _audioCeilingUs(index));

  int _audioFloorUs(int index) => index == 0
      ? 0
      : audios[index - 1].timelineStartUs + audios[index - 1].durationUs;

  int? _audioCeilingUs(int index) =>
      index == audios.length - 1 ? null : audios[index + 1].timelineStartUs;

  /// Cuts the clip under [positionUs] in two clips of the same source. The
  /// left part keeps the clip's id. Each part can later be trimmed back only
  /// up to the cut, never into the other part's media. Does nothing on a cut, at the ends, or
  /// when a part would be shorter than [minClipDurationUs].
  Project splitAt(int positionUs, {String Function() newId = newClipId}) {
    final split = _splitTrack(clips, locate(positionUs), newId);
    return split == null ? this : copyWith(clips: split);
  }

  /// Like [splitAt], for the audio under [positionUs].
  Project splitAudioAt(int positionUs, {String Function() newId = newClipId}) {
    final split = _splitTrack(
      audios,
      locateAudio(positionUs),
      newId,
      timed: true,
    );
    return split == null ? this : copyWith(audios: split);
  }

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

  /// Places clip [clipId] on the canvas with [transform].
  Project setTransform(String clipId, ClipTransform transform) =>
      _replace(clipId, (clip) => clip.copyWith(transform: transform));

  /// Sets the volume of a clip or audio, clamped to [0, maxClipVolume]; 0
  /// silences it.
  Project setVolume(String clipId, double volume) => _replace(
    clipId,
    (clip) => clip.copyWith(volume: volume.clamp(0, maxClipVolume)),
  );

  /// Sets the fades of a clip or audio. Each is clamped so that together
  /// they fit in the clip; a fade not given is kept.
  Project setFades(String clipId, {int? fadeInUs, int? fadeOutUs}) =>
      _replace(clipId, (clip) {
        final fadeIn = (fadeInUs ?? clip.fadeInUs).clamp(0, clip.durationUs);
        final fadeOut = (fadeOutUs ?? clip.fadeOutUs).clamp(
          0,
          clip.durationUs - fadeIn,
        );
        return clip.copyWith(fadeInUs: fadeIn, fadeOutUs: fadeOut);
      });

  /// Sets the speed of video clip [clipId], clamped to
  /// [minClipSpeed]..[maxClipSpeed]. Pictures and audios keep theirs.
  Project setSpeed(String clipId, double speed) {
    if (indexOfClip(clipId) < 0) return this;
    return _replace(clipId, (clip) => _withSpeed(clip, speed));
  }

  /// Sets the speed effects of video clip [clipId]: a ramp in of [inUs] of
  /// timeline from 1x to [inSpeed], and a ramp out of [outUs] from the body
  /// speed to [outSpeed]; 0 applies the speed at once. The speeds default to
  /// the clip's speed (or 2x at 1x) for a new ramp in, and for a new ramp out
  /// to 1x from a body at another speed or 2x from a body at 1x. Each length
  /// is clamped to what fits next to the other, and
  /// anything not given is kept. Does nothing on pictures and audios.
  Project setSpeedRamps(
    String clipId, {
    int? inUs,
    double? inSpeed,
    int? outUs,
    double? outSpeed,
  }) {
    if (indexOfClip(clipId) < 0) return this;
    return _replace(clipId, (clip) {
      if (clip.isImage) return clip;
      double limit(double v) => v.clamp(minClipSpeed, maxClipSpeed);
      var rampIn = clip.speedRampInUs;
      var rampOut = clip.speedRampOutUs;
      var speedIn = limit(
        inSpeed ??
            (rampIn > 0
                ? clip.speedRampInSpeed
                : (clip.speed != 1 ? clip.speed : 2)),
      );
      var speedOut = limit(
        // A new ramp out always changes something: back to 1x from a
        // faster or slower body, or to 2x from a body at 1x.
        outSpeed ??
            (rampOut > 0
                ? clip.speedRampOutSpeed
                : (clip.curve.bodySpeed != 1 ? 1 : 2)),
      );
      if (inUs != null) {
        rampIn = inUs.clamp(
          0,
          SpeedCurve.maxRampInUs(
            sourceSpanUs: clip.sourceSpanUs,
            inSpeed: speedIn,
            outUs: rampOut,
            outSpeed: speedOut,
          ),
        );
      }
      if (outUs != null) {
        rampOut = outUs.clamp(
          0,
          SpeedCurve.maxRampOutUs(
            sourceSpanUs: clip.sourceSpanUs,
            speed: clip.speed,
            inUs: rampIn,
            inSpeed: speedIn,
            outSpeed: speedOut,
          ),
        );
      }
      final ramped = clip.copyWith(
        speedRampInUs: rampIn,
        speedRampInSpeed: speedIn,
        speedRampOutUs: rampOut,
        speedRampOutSpeed: speedOut,
      );
      // Like a plain speed change, never leave the clip shorter than the
      // minimum: keep the previous ramps instead.
      return ramped.durationUs < minClipDurationUs ? clip : ramped;
    });
  }

  /// Sets the speed of every video clip; pictures keep theirs.
  Project setSpeedOfAll(double speed) {
    final edited = [for (final clip in clips) _withSpeed(clip, speed)];
    for (var i = 0; i < clips.length; i++) {
      if (edited[i] != clips[i]) return copyWith(clips: edited);
    }
    return this;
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
      return copyWith(audios: _placeAudio(audios, copy, relocate: false));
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
      return copyWith(audios: _placeAudio(rest, placed, relocate: false));
    }
    return copyWith(
      clips: [...track.take(index), edited, ...track.skip(index + 1)],
    );
  }

  /// Moves audio [audioId] to start at [startUs] of the timeline (clamped to
  /// 0). A piece that would start inside the previous audio goes to its end;
  /// the audios it overlaps move right just past it, in cascade, the others
  /// stay.
  Project moveAudio(String audioId, int startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final rest = [...audios.take(index), ...audios.skip(index + 1)];
    final moved = audios[index].copyWith(timelineStartUs: math.max(0, startUs));
    final placed = _placeAudio(rest, moved, relocate: true);
    final edited = copyWith(audios: placed);
    return edited == this ? this : edited;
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

  /// Adds [newAudios] one after another from the end of the last audio.
  Project appendAudios(List<Clip> newAudios) {
    var endUs = audiosDurationUs;
    final placed = <Clip>[];
    for (final audio in newAudios) {
      placed.add(audio.copyWith(timelineStartUs: endUs));
      endUs += audio.durationUs;
    }
    return copyWith(audios: [...audios, ...placed]);
  }

  /// Applies [edit] to the clip or audio [clipId].
  Project _replace(String clipId, Clip Function(Clip clip) edit) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final edited = _replaceIn(slot.track, slot.index, edit);
    if (edited == null) return this;
    return slot.isAudio ? copyWith(audios: edited) : copyWith(clips: edited);
  }
}

/// Shortest range of its source [clip] may keep: [minClipDurationUs] both
/// on the timeline and in the source, so any later speed keeps it playable.
int _minSpanUs(Clip clip) => math.max(
  minClipDurationUs,
  clip.fastestSpeed == 1
      ? minClipDurationUs
      : (minClipDurationUs * clip.fastestSpeed).round(),
);

/// [clip] at [speed], clamped so it stays at least [minClipDurationUs]
/// long; a picture keeps its own.
Clip _withSpeed(Clip clip, double speed) {
  if (clip.isImage) return clip;
  final fastest = math.max(
    1.0,
    math.min(maxClipSpeed, clip.sourceSpanUs / minClipDurationUs),
  );
  return clip.copyWith(speed: speed.clamp(minClipSpeed, fastest));
}

/// [track] with a copy of the item at [index] right after it.
List<Clip> _duplicateIn(List<Clip> track, int index, String Function() newId) {
  final copy = track[index].copyWith(id: newId());
  return [...track.take(index + 1), copy, ...track.skip(index + 1)];
}

/// [track] with the item at [index] edited, or null when nothing changes.
List<Clip>? _replaceIn(
  List<Clip> track,
  int index,
  Clip Function(Clip clip) edit,
) {
  final edited = edit(track[index]);
  if (edited == track[index]) return null;
  return [...track.take(index), edited, ...track.skip(index + 1)];
}

/// [audios] (sorted, not overlapping) with [piece] inserted at its
/// [Clip.timelineStartUs]. With [relocate], a piece starting inside the
/// previous audio goes to that audio's end. Audios the piece overlaps move
/// right just past it, in cascade; the first one it does not touch stops it.
List<Clip> _placeAudio(
  List<Clip> audios,
  Clip piece, {
  required bool relocate,
}) {
  var startUs = piece.timelineStartUs;
  final before = audios.where((a) => a.timelineStartUs < startUs).toList();
  if (relocate && before.isNotEmpty) {
    final previous = before.last;
    final previousEndUs = previous.timelineStartUs + previous.durationUs;
    if (startUs < previousEndUs) startUs = previousEndUs;
  }
  final result = [...before, piece.copyWith(timelineStartUs: startUs)];
  var cursorUs = startUs + piece.durationUs;
  var pushing = true;
  for (final audio in audios.skip(before.length)) {
    if (pushing && audio.timelineStartUs < cursorUs) {
      result.add(audio.copyWith(timelineStartUs: cursorUs));
      cursorUs += audio.durationUs;
    } else {
      pushing = false;
      result.add(audio);
    }
  }
  return result;
}

/// [track] with the item at [location] cut in two, or null when the cut
/// does not apply (see [ProjectEdits.splitAt]). With [timed] (audios), the
/// second part starts on the timeline where the first ends.
List<Clip>? _splitTrack(
  List<Clip> track,
  ClipLocation? location,
  String Function() newId, {
  bool timed = false,
}) {
  if (location == null) return null;
  final clip = track[location.clipIndex];
  final offsetUs = location.offsetUs;
  final cutUs = clip.startUs + clip.sourceOffset(offsetUs);
  if (offsetUs < minClipDurationUs ||
      clip.durationUs - offsetUs < minClipDurationUs ||
      cutUs - clip.startUs < minClipDurationUs ||
      clip.endUs - cutUs < minClipDurationUs) {
    return null;
  }
  // Both parts follow the clip's speed curve: the first ends at the speed
  // the cut falls on, the second goes on from it. A ramp in cannot start
  // above 1x, so a cut inside one leaves the second part at the body speed.
  final curve = clip.curve;
  final cutSpeed = curve.speedAt(offsetUs);
  final inRampIn = curve.rampInUs > 0 && offsetUs < curve.rampInUs;
  final outStartUs = clip.durationUs - curve.rampOutUs;
  final inRampOut = curve.rampOutUs > 0 && offsetUs > outStartUs;
  // A picture's pieces can still be stretched freely. The fade in stays at
  // the start and the fade out at the end.
  return [
    ...track.take(location.clipIndex),
    clip.copyWith(
      endUs: cutUs,
      limitEndUs: clip.isImage ? null : cutUs,
      fadeOutUs: 0,
      speedRampInUs: inRampIn ? offsetUs : curve.rampInUs,
      speedRampInSpeed: inRampIn ? cutSpeed : curve.rampInSpeed,
      speedRampOutUs: inRampOut ? offsetUs - outStartUs : 0,
      speedRampOutSpeed: inRampOut ? cutSpeed : 1,
    ),
    clip.copyWith(
      id: newId(),
      startUs: cutUs,
      limitStartUs: clip.isImage ? null : cutUs,
      fadeInUs: 0,
      speed: inRampOut ? cutSpeed : curve.bodySpeed,
      speedRampInUs: 0,
      speedRampOutUs: inRampOut ? clip.durationUs - offsetUs : curve.rampOutUs,
      timelineStartUs: timed ? clip.timelineStartUs + offsetUs : null,
    ),
    ...track.skip(location.clipIndex + 1),
  ];
}
