import 'dart:math' as math;

import 'clip.dart';
import 'clip_transform.dart';
import 'project.dart';

/// Shortest clip an edit may produce.
const minClipDurationUs = 100000;

/// Non-destructive edits. Each returns a new [Project], or the same instance
/// when the edit does not apply (unknown clip, nothing to change, invalid cut).
/// A frame of a clip's source, identified independently of the timeline.
class SourcePoint {
  const SourcePoint(this.clipId, this.sourceUs);

  final String clipId;
  final int sourceUs;
}

extension ProjectEdits on Project {
  int indexOfClip(String clipId) => clips.indexWhere((c) => c.id == clipId);

  /// Timeline position where the clip at [index] starts.
  int clipStartUs(int index) =>
      clips.take(index).fold(0, (sum, clip) => sum + clip.durationUs);

  /// The source frame shown at the timeline [positionUs], so it can be found
  /// again after an edit moves it.
  SourcePoint? sourceAt(int positionUs) {
    final location = locate(positionUs);
    if (location == null) return null;
    final clip = clips[location.clipIndex];
    return SourcePoint(clip.id, clip.startUs + location.offsetUs);
  }

  /// Timeline position of [point]. If its frame was trimmed away, the closest
  /// kept frame of the same clip; null if the clip no longer exists.
  int? positionOf(SourcePoint point) {
    final index = indexOfClip(point.clipId);
    if (index < 0) return null;
    final clip = clips[index];
    // Just before the end, so it stays on the clip's last frame.
    final lastUs = math.max(clip.startUs, clip.endUs - 1000);
    return clipStartUs(index) +
        point.sourceUs.clamp(clip.startUs, lastUs) -
        clip.startUs;
  }

  /// Moves the clip's start to [startUs] of its source. Inward trims, outward
  /// recovers trimmed media down to the clip's [Clip.limitStartUs].
  Project trimStart(String clipId, int startUs) => _replace(clipId, (clip) {
    final maxStartUs = clip.endUs - minClipDurationUs;
    if (maxStartUs < clip.limitStartUs) return clip;
    return clip.copyWith(startUs: startUs.clamp(clip.limitStartUs, maxStartUs));
  });

  /// Moves the clip's end to [endUs] of its source, up to [Clip.limitEndUs].
  Project trimEnd(String clipId, int endUs) => _replace(clipId, (clip) {
    final minEndUs = clip.startUs + minClipDurationUs;
    if (minEndUs > clip.limitEndUs) return clip;
    return clip.copyWith(endUs: endUs.clamp(minEndUs, clip.limitEndUs));
  });

  /// Cuts the clip under [positionUs] in two clips of the same source. The
  /// left part keeps the clip's id. Each part can later be trimmed back only
  /// up to the cut, never into the other part's media. Does nothing on a cut, at the ends, or
  /// when a part would be shorter than [minClipDurationUs].
  Project splitAt(int positionUs, {String Function() newId = newClipId}) {
    final location = locate(positionUs);
    if (location == null) return this;
    final clip = clips[location.clipIndex];
    final offsetUs = location.offsetUs;
    if (offsetUs < minClipDurationUs ||
        clip.durationUs - offsetUs < minClipDurationUs) {
      return this;
    }
    final cutUs = clip.startUs + offsetUs;
    return copyWith(
      clips: [
        ...clips.take(location.clipIndex),
        clip.copyWith(endUs: cutUs, limitEndUs: cutUs),
        clip.copyWith(id: newId(), startUs: cutUs, limitStartUs: cutUs),
        ...clips.skip(location.clipIndex + 1),
      ],
    );
  }

  /// Removes the clip; the following ones move back, leaving no gap. The
  /// last remaining clip cannot be removed.
  Project remove(String clipId) {
    final index = indexOfClip(clipId);
    if (index < 0 || clips.length == 1) return this;
    return copyWith(clips: [...clips.take(index), ...clips.skip(index + 1)]);
  }

  /// Places clip [clipId] on the canvas with [transform].
  Project setTransform(String clipId, ClipTransform transform) =>
      _replace(clipId, (clip) => clip.copyWith(transform: transform));

  /// Adds [newClips] after the last clip.
  Project append(List<Clip> newClips) =>
      copyWith(clips: [...clips, ...newClips]);

  Project _replace(String clipId, Clip Function(Clip clip) edit) {
    final index = indexOfClip(clipId);
    if (index < 0) return this;
    final edited = edit(clips[index]);
    if (edited == clips[index]) return this;
    return copyWith(
      clips: [...clips.take(index), edited, ...clips.skip(index + 1)],
    );
  }
}
