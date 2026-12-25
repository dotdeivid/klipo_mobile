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

  int indexOfAudio(String audioId) => audios.indexWhere((a) => a.id == audioId);

  bool isAudio(String id) => indexOfAudio(id) >= 0;

  /// The video clip or audio with [id], or null.
  Clip? findClip(String id) {
    for (final clip in clips) {
      if (clip.id == id) return clip;
    }
    for (final audio in audios) {
      if (audio.id == id) return audio;
    }
    return null;
  }

  /// Timeline position where the audio at [index] starts.
  int audioStartUs(int index) =>
      audios.take(index).fold(0, (sum, audio) => sum + audio.durationUs);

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

  /// Moves the start of a clip or audio to [startUs] of its source. Inward trims, outward
  /// recovers trimmed media down to the clip's [Clip.limitStartUs].
  Project trimStart(String clipId, int startUs) => _replace(clipId, (clip) {
    final maxStartUs = clip.endUs - minClipDurationUs;
    if (maxStartUs < clip.limitStartUs) return clip;
    return clip.copyWith(startUs: startUs.clamp(clip.limitStartUs, maxStartUs));
  });

  /// Moves the end of a clip or audio to [endUs] of its source, up to
  /// [Clip.limitEndUs].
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
    final split = _splitTrack(clips, positionUs, newId);
    return split == null ? this : copyWith(clips: split);
  }

  /// Like [splitAt], for the audio under [positionUs].
  Project splitAudioAt(int positionUs, {String Function() newId = newClipId}) {
    final split = _splitTrack(audios, positionUs, newId);
    return split == null ? this : copyWith(audios: split);
  }

  /// Removes a clip or an audio; the following ones move back, leaving no
  /// gap. The last remaining clip cannot be removed; audios always can.
  Project remove(String clipId) {
    final audioIndex = indexOfAudio(clipId);
    if (audioIndex >= 0) {
      return copyWith(
        audios: [...audios.take(audioIndex), ...audios.skip(audioIndex + 1)],
      );
    }
    final index = indexOfClip(clipId);
    if (index < 0 || clips.length == 1) return this;
    return copyWith(clips: [...clips.take(index), ...clips.skip(index + 1)]);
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

  /// Adds [newClips] after the last clip.
  Project append(List<Clip> newClips) =>
      copyWith(clips: [...clips, ...newClips]);

  /// Adds [newAudios] after the last audio.
  Project appendAudios(List<Clip> newAudios) =>
      copyWith(audios: [...audios, ...newAudios]);

  /// Applies [edit] to the clip or audio [clipId].
  Project _replace(String clipId, Clip Function(Clip clip) edit) {
    final audioIndex = indexOfAudio(clipId);
    if (audioIndex >= 0) {
      final edited = _replaceIn(audios, audioIndex, edit);
      return edited == null ? this : copyWith(audios: edited);
    }
    final index = indexOfClip(clipId);
    if (index < 0) return this;
    final edited = _replaceIn(clips, index, edit);
    return edited == null ? this : copyWith(clips: edited);
  }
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

/// [track] with the item under [positionUs] cut in two, or null when the cut
/// does not apply (see [ProjectEdits.splitAt]).
List<Clip>? _splitTrack(
  List<Clip> track,
  int positionUs,
  String Function() newId,
) {
  final location = locateIn(track, positionUs);
  if (location == null) return null;
  final clip = track[location.clipIndex];
  final offsetUs = location.offsetUs;
  if (offsetUs < minClipDurationUs ||
      clip.durationUs - offsetUs < minClipDurationUs) {
    return null;
  }
  final cutUs = clip.startUs + offsetUs;
  // A picture's pieces can still be stretched freely. The fade in stays at
  // the start and the fade out at the end.
  return [
    ...track.take(location.clipIndex),
    clip.copyWith(
      endUs: cutUs,
      limitEndUs: clip.isImage ? null : cutUs,
      fadeOutUs: 0,
    ),
    clip.copyWith(
      id: newId(),
      startUs: cutUs,
      limitStartUs: clip.isImage ? null : cutUs,
      fadeInUs: 0,
    ),
    ...track.skip(location.clipIndex + 1),
  ];
}
