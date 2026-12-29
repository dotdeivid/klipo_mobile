import 'dart:math' as math;

import 'clip.dart';
import 'project.dart';

/// A frame of a clip's source, identified independently of the timeline.
class SourcePoint {
  const SourcePoint(this.clipId, this.sourceUs);

  final String clipId;
  final int sourceUs;
}

/// Read-only questions about a [Project].
extension ProjectQueries on Project {
  int indexOfClip(String clipId) => clips.indexWhere((c) => c.id == clipId);

  int indexOfAudio(String audioId) => audios.indexWhere((a) => a.id == audioId);

  bool isAudio(String id) => indexOfAudio(id) >= 0;

  /// The video clip or audio with [id], or null.
  Clip? findClip(String id) => switch (locateItem(id)) {
    final slot? => slot.track[slot.index],
    null => null,
  };

  /// The video clip or picture with [id], or null (an audio is not one).
  VisualClip? findVisual(String id) => switch (findClip(id)) {
    final VisualClip clip => clip,
    _ => null,
  };

  /// Timeline position where the audio at [index] starts.
  int audioStartUs(int index) => audios[index].timelineStartUs;

  /// Where timeline [positionUs] falls on the audio row: the audio under it
  /// and the offset inside it, or null on a gap or past the last audio.
  /// The end of an audio belongs to the next one that starts there.
  ClipLocation? locateAudio(int positionUs) {
    for (var i = 0; i < audios.length; i++) {
      final audio = audios[i];
      if (positionUs >= audio.timelineStartUs &&
          positionUs < audio.timelineStartUs + audio.durationUs) {
        return ClipLocation(i, positionUs - audio.timelineStartUs);
      }
    }
    return null;
  }

  /// Timeline position where the clip at [index] starts.
  int clipStartUs(int index) =>
      clips.take(index).fold(0, (sum, clip) => sum + clip.durationUs);

  /// Longest transition clip [index] can have into the next one: up to
  /// [maxTransitionUs] and the shorter of both clips; 0 for the last clip.
  int transitionLimitAt(int index) {
    if (index < 0 || index >= clips.length - 1) return 0;
    return math.min(
      maxTransitionUs,
      math.min(clips[index].durationUs, clips[index + 1].durationUs),
    );
  }

  /// The fades clip [index] plays: its own, and where a fade-to-black
  /// transition closes the previous clip into it or it into the next one, at
  /// least half the transition (the other half is on the other clip). Never
  /// longer than the clip. The stored fades stay the user's own.
  ClipFades effectiveFadesAt(int index) {
    final clip = clips[index];
    var inUs = clip.fades.inUs;
    var outUs = clip.fades.outUs;
    if (index > 0) {
      final half = _halfTransition(index - 1, TransitionType.fadeBlack);
      if (half > inUs) inUs = half;
    }
    final half = _halfTransition(index, TransitionType.fadeBlack);
    if (half > outUs) outUs = half;
    return ClipFades(inUs: inUs, outUs: outUs).fitTo(clip.durationUs);
  }

  /// The zoom and blur clip [index] plays at its ends: half the transition
  /// of each kind, at the start from the previous clip's transition and at
  /// the end from its own.
  TransitionSpans transitionSpansAt(int index) {
    ClipFades span(TransitionType type) => ClipFades(
      inUs: index > 0 ? _halfTransition(index - 1, type) : 0,
      outUs: _halfTransition(index, type),
    );
    return TransitionSpans(
      zoom: span(TransitionType.zoom),
      blur: span(TransitionType.blur),
    );
  }

  /// [transitionSpansAt] of every video clip.
  List<TransitionSpans> get transitionSpans => [
    for (var i = 0; i < clips.length; i++) transitionSpansAt(i),
  ];

  /// The video clips as they play: each with its [effectiveFadesAt].
  List<VisualClip> get clipsAsPlayed => [
    for (var i = 0; i < clips.length; i++)
      clips[i].copyWith(fades: effectiveFadesAt(i)),
  ];

  /// Half the [type] transition after clip [index] (0 for none or another
  /// type), as long as it fits.
  int _halfTransition(int index, TransitionType type) {
    final transition = clips[index].transition;
    if (transition == null || transition.type != type) return 0;
    return math.min(transition.durationUs, transitionLimitAt(index)) ~/ 2;
  }

  /// The source frame shown at the timeline [positionUs], so it can be found
  /// again after an edit moves it.
  SourcePoint? sourceAt(int positionUs) {
    final location = locate(positionUs);
    if (location == null) return null;
    final clip = clips[location.clipIndex];
    return SourcePoint(
      clip.id,
      clip.startUs + clip.sourceOffset(location.offsetUs),
    );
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
        clip.timelineOffset(
          point.sourceUs.clamp(clip.startUs, lastUs) - clip.startUs,
        );
  }

  /// The speed every video clip shares, or null when they differ or there
  /// are only pictures.
  double? get commonSpeed {
    double? speed;
    for (final clip in clips) {
      if (clip.isImage) continue;
      if (speed != null && clip.speed.base != speed) return null;
      speed = clip.speed.base;
    }
    return speed;
  }
}

/// Where an id lives: [track] is the project's clips or audios, [isAudio]
/// tells which one.
typedef ItemSlot = ({List<Clip> track, int index, bool isAudio});

extension ProjectLocator on Project {
  /// The track and index of the clip or audio [id]; audios are looked up
  /// first. Null when there is none.
  ItemSlot? locateItem(String id) {
    final audioIndex = indexOfAudio(id);
    if (audioIndex >= 0) {
      return (track: audios, index: audioIndex, isAudio: true);
    }
    final index = indexOfClip(id);
    if (index >= 0) return (track: clips, index: index, isAudio: false);
    return null;
  }
}
