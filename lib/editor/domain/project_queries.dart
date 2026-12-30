import 'dart:math' as math;

import 'clip.dart';
import 'project.dart';

/// A frame of a clip's source, identified independently of the timeline.
class SourcePoint {
  const SourcePoint(this.clipId, this.sourceUs);

  final String clipId;
  final SourceUs sourceUs;
}

/// Read-only questions about a [Project].
extension ProjectQueries on Project {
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
  TimelineUs audioStartUs(int index) => audios[index].timelineStartUs;

  /// Where timeline [positionUs] falls on the audio row: the audio under it
  /// and the offset inside it, or null on a gap or past the last audio.
  /// The end of an audio belongs to the next one that starts there.
  ClipLocation? locateAudio(TimelineUs positionUs) {
    for (var i = 0; i < audios.length; i++) {
      final audio = audios[i];
      if (positionUs >= audio.timelineStartUs &&
          positionUs < audio.timelineStartUs + audio.durationUs) {
        return ClipLocation(i, positionUs - audio.timelineStartUs);
      }
    }
    return null;
  }

  /// Longest transition clip [index] can have into the next one, on each
  /// side of the cut: up to [maxTransitionUs], and what is left of both
  /// clips once the transitions at their other ends are taken; 0 for the
  /// last clip.
  int transitionLimitAt(int index) {
    if (index < 0 || index >= clips.length - 1) return 0;
    final left = clips[index].durationUs.us - _storedTransitionUs(index - 1);
    final right =
        clips[index + 1].durationUs.us - _storedTransitionUs(index + 1);
    return math.max(0, math.min(maxTransitionUs, math.min(left, right)));
  }

  /// The stored duration of the transition after clip [index], 0 for none
  /// or outside the clips.
  int _storedTransitionUs(int index) => index < 0 || index >= clips.length
      ? 0
      : clips[index].transition?.durationUs ?? 0;

  /// The fades clip [index] plays: its own, and where a fade-to-black
  /// transition closes the previous clip into it or it into the next one, at
  /// least the transition's length (it plays as long again on the other
  /// clip). Never longer than the clip. The stored fades stay the user's own.
  ClipFades effectiveFadesAt(int index) {
    final clip = clips[index];
    var inUs = clip.fades.inUs;
    var outUs = clip.fades.outUs;
    if (index > 0) {
      final span = _transitionSpan(index - 1, TransitionType.fadeBlack);
      if (span > inUs) inUs = span;
    }
    final span = _transitionSpan(index, TransitionType.fadeBlack);
    if (span > outUs) outUs = span;
    return ClipFades(inUs: inUs, outUs: outUs).fitTo(clip.durationUs);
  }

  /// The zoom and blur clip [index] plays at its ends: the whole transition
  /// of each kind, at the start from the previous clip's transition and at
  /// the end from its own, never longer than the clip together. An end with
  /// a zoom or zoom-out transition plays that one; otherwise the clip's own
  /// zoom.
  TransitionSpans transitionSpansAt(int index) {
    final clip = clips[index];
    ClipFades span(TransitionType type) => ClipFades(
      inUs: index > 0 ? _transitionSpan(index - 1, type) : 0,
      outUs: _transitionSpan(index, type),
    ).fitTo(clip.durationUs);
    final grow = span(TransitionType.zoom);
    final shrink = span(TransitionType.zoomOut);
    final inUs = math.max(grow.inUs, shrink.inUs);
    final outUs = math.max(grow.outUs, shrink.outUs);
    return TransitionSpans(
      zoom: ClipZoom(
        inUs: inUs > 0 ? inUs : clip.zoom.inUs,
        inScale: inUs > 0
            ? (grow.inUs > 0 ? zoomOutStartScale : zoomInStartScale)
            : clip.zoom.inScale,
        outUs: outUs > 0 ? outUs : clip.zoom.outUs,
        outScale: outUs > 0
            ? (grow.outUs > 0 ? zoomInEndScale : zoomOutEndScale)
            : clip.zoom.outScale,
      ).fitTo(clip.durationUs),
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

  /// How long the [type] transition after clip [index] plays on each side
  /// of the cut (0 for none or another type), as long as it fits.
  int _transitionSpan(int index, TransitionType type) {
    final transition = clips[index].transition;
    if (transition == null || transition.type != type) return 0;
    return math.min(transition.durationUs, transitionLimitAt(index));
  }

  /// The source frame shown at the timeline [positionUs], so it can be found
  /// again after an edit moves it.
  SourcePoint? sourceAt(TimelineUs positionUs) {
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
  TimelineUs? positionOf(SourcePoint point) {
    final index = indexOfClip(point.clipId);
    if (index < 0) return null;
    final clip = clips[index];
    // Just before the end, so it stays on the clip's last frame.
    final last = clip.startUs.max(clip.endUs - lastFrameMargin);
    return clipStartUs(index) +
        clip.timelineOffset(
          point.sourceUs.clamp(clip.startUs, last) - clip.startUs,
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
