import 'dart:math' as math;

import 'audio_edits.dart';
import 'clip.dart';
import 'overlay_edits.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Trimming and cutting of clips and audios.
extension ClipTrimEdits on Project {
  /// Moves the start of a clip or audio to [startUs] of its source. Inward trims, outward
  /// recovers trimmed media down to the clip's [Clip.limitStartUs].
  ///
  /// An audio keeps its right end in place: its timeline start moves with the
  /// trim, never before the previous audio's end nor 0. An audio slid before
  /// 0 is trimmed from what shows at 0 (see [audioFromZero]): what hung
  /// before is dropped.
  ///
  /// For an overlay, [startUs] is a timeline position (see
  /// [OverlayEdits.trimOverlayStart]).
  Project trimStart(String clipId, int startUs) {
    if (isOverlay(clipId)) return trimOverlayStart(clipId, startUs);
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final audioIndex = slot.isAudio ? slot.index : -1;
    return replaceItem(clipId, (item) {
      final clip = item is AudioClip && audioIndex == 0
          ? audioFromZero(item)
          : item;
      final maxStartUs = clip.endUs - _minSpanUs(clip);
      var minStartUs = clip.limitStartUs;
      if (clip is AudioClip) {
        // Source time recoverable before the piece bumps into its neighbour.
        final roomUs = clip.timelineStartUs - _audioFloorUs(audioIndex);
        minStartUs = math.max(
          minStartUs,
          clip.startUs - clip.sourceOffset(roomUs),
        );
      }
      if (maxStartUs < minStartUs) return item;
      final trimmed = clip.copyWith(
        startUs: startUs.clamp(minStartUs, maxStartUs),
      );
      return clip is AudioClip && trimmed is AudioClip
          ? trimmed.copyWith(
              timelineStartUs:
                  clip.timelineStartUs + clip.durationUs - trimmed.durationUs,
            )
          : trimmed;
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
    return replaceItem(clipId, (clip) {
      final minEndUs = clip.startUs + _minSpanUs(clip);
      var maxEndUs = clip.limitEndUs;
      final ceilingUs = audioIndex < 0 ? null : _audioCeilingUs(audioIndex);
      if (clip is AudioClip && ceilingUs != null) {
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
    final location = locate(positionUs);
    final cut = location == null
        ? null
        : _cutOf(clips[location.clipIndex], location);
    if (location == null || cut == null) return this;
    final clip = clips[location.clipIndex];
    return copyWith(
      clips: [
        ...clips.take(location.clipIndex),
        // The first part meets the second with a plain cut; the second keeps
        // the transition out.
        clip.copyWith(
          endUs: cut.cutUs,
          limitEndUs: clip.isImage ? null : cut.cutUs,
          clearTransition: true,
          fades: cut.firstFades,
          speed: cut.firstSpeed,
        ),
        clip.copyWith(
          id: newId(),
          startUs: cut.cutUs,
          limitStartUs: clip.isImage ? null : cut.cutUs,
          fades: cut.secondFades,
          speed: cut.secondSpeed,
        ),
        ...clips.skip(location.clipIndex + 1),
      ],
    );
  }

  /// Like [splitAt], for the audio under [positionUs]. The second part
  /// starts on the timeline where the first ends.
  Project splitAudioAt(int positionUs, {String Function() newId = newClipId}) {
    final location = locateAudio(positionUs);
    if (location == null) return this;
    final audio = audios[location.clipIndex];
    final cut = _cutOf(audio, location);
    if (cut == null) return this;
    return copyWith(
      audios: keepAudiosVisible([
        ...audios.take(location.clipIndex),
        audio.copyWith(
          endUs: cut.cutUs,
          limitEndUs: cut.cutUs,
          fades: cut.firstFades,
          speed: cut.firstSpeed,
        ),
        audio.copyWith(
          id: newId(),
          startUs: cut.cutUs,
          limitStartUs: cut.cutUs,
          fades: cut.secondFades,
          speed: cut.secondSpeed,
          timelineStartUs: audio.timelineStartUs + location.offsetUs,
        ),
        ...audios.skip(location.clipIndex + 1),
      ]),
    );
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

/// How a clip splits in two at a cut: the source time of the cut and the
/// fades and speed of each part.
typedef _Cut = ({
  int cutUs,
  ClipFades firstFades,
  ClipSpeed firstSpeed,
  ClipFades secondFades,
  ClipSpeed secondSpeed,
});

/// The cut of [clip] at [location], or null when it does not apply (see
/// [ProjectEdits.splitAt]).
_Cut? _cutOf(Clip clip, ClipLocation location) {
  final offsetUs = location.offsetUs;
  final cutUs = clip.startUs + clip.sourceOffset(offsetUs);
  if (offsetUs < minClipDurationUs ||
      clip.durationUs - offsetUs < minClipDurationUs ||
      cutUs - clip.startUs < minClipDurationUs ||
      clip.endUs - cutUs < minClipDurationUs) {
    return null;
  }
  // Both parts follow the clip's speed curve: the first ends at the speed
  // the cut falls on, the second goes on from it. A cut inside the ramp in
  // leaves the rest of the ramp to the second part, which starts it at the
  // speed of the cut, so the total length does not change.
  final curve = clip.curve;
  final cutSpeed = curve.speedAt(offsetUs);
  final inRampIn = curve.rampInUs > 0 && offsetUs < curve.rampInUs;
  final outStartUs = clip.durationUs - curve.rampOutUs;
  final inRampOut = curve.rampOutUs > 0 && offsetUs > outStartUs;
  // A picture's pieces can still be stretched freely. The fade in stays at
  // the start and the fade out at the end.
  return (
    cutUs: cutUs,
    firstFades: clip.fades.copyWith(outUs: 0),
    firstSpeed: clip.speed.copyWith(
      rampInUs: inRampIn ? offsetUs : curve.rampInUs,
      rampInSpeed: inRampIn ? cutSpeed : curve.rampInSpeed,
      rampOutUs: inRampOut ? offsetUs - outStartUs : 0,
      rampOutSpeed: inRampOut ? cutSpeed : 1,
    ),
    secondFades: clip.fades.copyWith(inUs: 0),
    secondSpeed: clip.speed.tailFrom(offsetUs, clip.endUs - clip.startUs),
  );
}
