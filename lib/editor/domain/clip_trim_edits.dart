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
  Project trimStart(String clipId, SourceUs startUs) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final audioIndex = slot.isAudio ? slot.index : -1;
    return replaceItem(clipId, (item) {
      final clip = item is AudioClip && audioIndex == 0
          ? audioFromZero(item)
          : item;
      final maxStartUs = clip.endUs - _minSpan(clip);
      var minStartUs = clip.limitStartUs;
      if (clip is AudioClip) {
        // Source time recoverable before the piece bumps into its neighbour.
        final room = clip.timelineStartUs - _audioFloor(audioIndex);
        minStartUs = minStartUs.max(clip.startUs - clip.sourceOffset(room));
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
  Project trimEnd(String clipId, SourceUs endUs) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final audioIndex = slot.isAudio ? slot.index : -1;
    return replaceItem(clipId, (clip) {
      final minEndUs = clip.startUs + _minSpan(clip);
      var maxEndUs = clip.limitEndUs;
      final ceiling = audioIndex < 0 ? null : _audioCeiling(audioIndex);
      if (clip is AudioClip && ceiling != null) {
        maxEndUs = maxEndUs.min(
          clip.startUs + clip.sourceOffset(ceiling - clip.timelineStartUs),
        );
      }
      if (minEndUs > maxEndUs) return clip;
      return clip.copyWith(endUs: endUs.clamp(minEndUs, maxEndUs));
    });
  }

  /// Timeline limits of audio [index] while it is trimmed: it may not start
  /// before the previous audio's end (or 0), nor end after the next one's
  /// start (null when it is the last).
  ({TimelineUs floorUs, TimelineUs? ceilingUs}) audioTrimLimits(int index) =>
      (floorUs: _audioFloor(index), ceilingUs: _audioCeiling(index));

  TimelineUs _audioFloor(int index) => index == 0
      ? TimelineUs.zero
      : audios[index - 1].timelineStartUs + audios[index - 1].durationUs;

  TimelineUs? _audioCeiling(int index) =>
      index == audios.length - 1 ? null : audios[index + 1].timelineStartUs;

  /// Cuts the clip under [positionUs] in two clips of the same source. The
  /// left part keeps the clip's id. Overlays linked to the clip are cut with
  /// it, the pieces over the right part following it, locked as they were (see
  /// [_freeCutPiece]). Each part can later be trimmed back only
  /// up to the cut, never into the other part's media. Does nothing on a cut, at the ends, or
  /// when a part would be shorter than [minClipDurationUs].
  Project splitAt(
    TimelineUs positionUs, {
    String Function() newId = newClipId,
  }) {
    final location = locate(positionUs);
    final cut = location == null
        ? null
        : _cutOf(clips[location.clipIndex], location);
    if (location == null || cut == null) return this;
    final clip = clips[location.clipIndex];
    final secondId = newId();
    return _freeCutPiece(clip.id, secondId, positionUs).copyWith(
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
          zoom: clip.zoom.startOnly,
        ),
        clip.copyWith(
          id: secondId,
          startUs: cut.cutUs,
          limitStartUs: clip.isImage ? null : cut.cutUs,
          fades: cut.secondFades,
          speed: cut.secondSpeed,
          zoom: clip.zoom.endOnly,
        ),
        ...clips.skip(location.clipIndex + 1),
      ],
    );
  }

  /// Like [splitAt], for the audio under [positionUs]. The second part
  /// starts on the timeline where the first ends.
  Project splitAudioAt(
    TimelineUs positionUs, {
    String Function() newId = newClipId,
  }) {
    final location = locateAudio(positionUs);
    if (location == null) return this;
    final audio = audios[location.clipIndex];
    final cut = _cutOf(audio, location);
    if (cut == null) return this;
    final secondId = newId();
    return _freeCutPiece(audio.id, secondId, positionUs).copyWith(
      audios: keepAudiosVisible([
        ...audios.take(location.clipIndex),
        audio.copyWith(
          endUs: cut.cutUs,
          limitEndUs: cut.cutUs,
          fades: cut.firstFades,
          speed: cut.firstSpeed,
        ),
        audio.copyWith(
          id: secondId,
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

  /// This project once [cutId] is cut at [cutUs] and its right part becomes
  /// [secondId]: overlays linked to it that cross the cut are cut there too
  /// (see [OverlayEdits.splitOverlayAt]), and those from the cut on follow
  /// the right part, locked as they were: each part keeps its own text.
  Project _freeCutPiece(String cutId, String secondId, TimelineUs cutUs) {
    var result = this;
    for (final overlay in overlays) {
      if (overlay.content.linkedAudioId != cutId) continue;
      if (overlay.startUs < cutUs && overlay.endUs > cutUs) {
        result = result.splitOverlayAt(overlay.id, cutUs);
      }
    }
    return result.copyWith(
      overlays: [
        for (final overlay in result.overlays)
          overlay.content.linkedAudioId == cutId && overlay.startUs >= cutUs
              ? overlay.copyWith(
                  content: overlay.content.withLinkedAudio(secondId),
                )
              : overlay,
      ],
    );
  }
}

/// Shortest range of its source [clip] may keep: [minClipDurationUs] both
/// on the timeline and in the source, so any later speed keeps it playable.
SourceUs _minSpan(Clip clip) => minClipSource.max(
  clip.fastestSpeed == 1
      ? minClipSource
      : SourceUs((minClipDurationUs * clip.fastestSpeed).round()),
);

/// How a clip splits in two at a cut: the source time of the cut and the
/// fades and speed of each part.
typedef _Cut = ({
  SourceUs cutUs,
  ClipFades firstFades,
  ClipSpeed firstSpeed,
  ClipFades secondFades,
  ClipSpeed secondSpeed,
});

/// The cut of [clip] at [location], or null when it does not apply (see
/// [ProjectEdits.splitAt]).
_Cut? _cutOf(Clip clip, ClipLocation location) {
  final offset = location.offsetUs;
  var cutUs = clip.startUs + clip.sourceOffset(offset);
  if (offset < minClipTimeline ||
      clip.durationUs - offset < minClipTimeline ||
      cutUs - clip.startUs < minClipSource ||
      clip.endUs - cutUs < minClipSource) {
    return null;
  }
  // Both parts follow the clip's speed curve: the first ends at the speed
  // the cut falls on, the second goes on from it, so the total length does
  // not change (see ClipSpeed.headTo and ClipSpeed.tailFrom).
  final firstSpeed = clip.speed.headTo(offset, clip.endUs - clip.startUs);
  final secondSpeed = clip.speed.tailFrom(offset, clip.endUs - clip.startUs);
  // Each part's duration is rounded on its own, so the halves may not add up
  // to the clip's. Move the cut a few source microseconds (imperceptible) to
  // the nearest point where the parts last exactly [offsetUs] and the rest;
  // if none exists, the sum stays within 1 us.
  final wantSecond = clip.durationUs - offset;
  bool exact(SourceUs cut) =>
      cut - clip.startUs >= minClipSource &&
      clip.endUs - cut >= minClipSource &&
      _durationOf(firstSpeed, cut - clip.startUs) == offset &&
      _durationOf(secondSpeed, clip.endUs - cut) == wantSecond;
  final reach = clip.fastestSpeed.ceil() + 1;
  search:
  for (var shift = 0; shift <= reach; shift++) {
    for (final candidate in [
      cutUs + SourceUs(shift),
      cutUs - SourceUs(shift),
    ]) {
      if (exact(candidate)) {
        cutUs = candidate;
        break search;
      }
    }
  }
  // A picture's pieces can still be stretched freely. The fade in stays at
  // the start and the fade out at the end.
  return (
    cutUs: cutUs,
    firstFades: clip.fades.copyWith(outUs: 0),
    firstSpeed: firstSpeed,
    secondFades: clip.fades.copyWith(inUs: 0),
    secondSpeed: secondSpeed,
  );
}

/// Timeline length of a part of [spanUs] of source at [speed], once its ramps
/// are fitted to it as a copy does.
TimelineUs _durationOf(ClipSpeed speed, SourceUs span) =>
    speed.fitTo(span).curveFor(span).duration;
