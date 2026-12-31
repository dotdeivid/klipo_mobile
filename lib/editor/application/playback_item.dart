import 'dart:math' as math;

import '../domain/clip.dart';
import '../domain/clip_filter.dart';
import '../domain/clip_transform.dart';
import '../domain/speed_curve.dart';

/// One item of the native playlist: a range of a source (or a picture),
/// where it starts on the timeline, its speed, the gain of its sound and
/// its fades (in timeline time). A [VisualPlaybackItem] also has a picture to
/// place and color; an [AudioPlaybackItem] has only sound.
sealed class PlaybackItem {
  const PlaybackItem({
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    required this.timelineStartUs,
    this.volume = 1,
    this.fades = ClipFades.none,
    this.speed = ClipSpeed.none,
  });

  final String sourceUri;
  final SourceUs sourceDurationUs;
  final SourceUs startUs;
  final SourceUs endUs;
  final TimelineUs timelineStartUs;
  final double volume;
  final ClipFades fades;
  final ClipSpeed speed;

  /// Speed of the middle of the item (its general speed).
  double get bodySpeed => speed.bodySpeed;

  /// The speed curve of the whole item, which the engine receives
  /// precomputed (see [SpeedCurve.stepStarts]).
  SpeedCurve get curve => _curve(endUs);

  /// Length on the timeline, after the [speed] and its ramps.
  TimelineUs get durationUs => _curve(endUs).duration;

  /// Source time covered by [timelineUs] of this item.
  SourceUs sourceOffset(TimelineUs timeline) =>
      _curve(endUs).sourceAt(timeline);

  /// The speed curve of this item's range cut at [endUs].
  SpeedCurve _curve(SourceUs endUs) => speed.curveFor(endUs - startUs);

  /// The same item ending at [endUs] of its source, with [fadeOutUs] and the
  /// ramp out ([rampOutUs] to [rampOutSpeed]) at its new end; the fade in is
  /// shortened if it no longer fits.
  PlaybackItem cutAt(
    SourceUs endUs, {
    required int fadeOutUs,
    int rampOutUs = 0,
    double rampOutSpeed = 1,
    int rampOutFadeUs = 0,
    TransitionSpans endSpans = TransitionSpans.none,
  });

  /// The speed and fades of the item once cut at [endUs].
  ({ClipSpeed speed, ClipFades fades}) _cutLook(
    SourceUs endUs,
    int fadeOutUs,
    int rampOutUs,
    double rampOutSpeed,
    int rampOutFadeUs,
  ) {
    final newSpeed = speed
        .copyWith(
          rampOutUs: rampOutUs,
          rampOutSpeed: rampOutSpeed,
          rampOutFadeUs: rampOutFadeUs,
        )
        .fitTo(endUs - startUs);
    final length = newSpeed.curveFor(endUs - startUs).duration.us;
    final fadeOut = math.min(fadeOutUs, length);
    return (
      speed: newSpeed,
      fades: ClipFades(
        inUs: math.min(fades.inUs, length - fadeOut),
        outUs: fadeOut,
      ),
    );
  }

  /// The same item playing at [volume].
  PlaybackItem withVolume(double volume);

  /// Whether [next], the item that follows on the timeline, continues this
  /// one exactly where it ends and sounds the same, with no fade or speed
  /// ramp on the cut: both can then be played as one item, so playback
  /// crosses the cut without seeking. The pictures and the look (visual
  /// items), or the gap on the timeline (audios), are checked by the
  /// subtypes. [withTransforms] also asks for the same placement.
  bool canMergeWith(PlaybackItem next, {bool withTransforms = false}) =>
      fades.outUs == 0 &&
      next.fades.inUs == 0 &&
      !speed.hasRampOut &&
      !next.speed.hasRampIn &&
      sourceUri == next.sourceUri &&
      endUs == next.startUs &&
      bodySpeed == next.bodySpeed &&
      volume == next.volume;

  bool _sameBase(PlaybackItem other) =>
      other.sourceUri == sourceUri &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.timelineStartUs == timelineStartUs &&
      other.volume == volume &&
      other.fades == fades &&
      other.speed == speed;
}

/// A video or picture of the video track: it also has a [transform], a color
/// [filter] and [adjust], and the zoom and blur of its transitions.
class VisualPlaybackItem extends PlaybackItem {
  const VisualPlaybackItem({
    required super.sourceUri,
    required super.sourceDurationUs,
    required super.startUs,
    required super.endUs,
    required super.timelineStartUs,
    super.volume,
    super.fades,
    super.speed,
    this.transform = ClipTransform.identity,
    this.isImage = false,
    this.filter,
    this.adjust = ClipAdjust.neutral,
    this.spans = TransitionSpans.none,
  });

  /// The item that plays [clip] from [timelineStartUs] of the timeline.
  /// [volume] is the clip's own gain, or 0 when the videos are muted;
  /// [withTransforms] carries the clip's placement (the export draws it
  /// itself, the preview does not), and [spans] its transitions' zoom and blur.
  factory VisualPlaybackItem.fromClip(
    VisualClip clip, {
    required TimelineUs timelineStartUs,
    required TransitionSpans spans,
    required bool withTransforms,
    required bool videoMuted,
  }) => VisualPlaybackItem(
    sourceUri: clip.sourceUri,
    sourceDurationUs: clip.sourceDurationUs,
    startUs: clip.startUs,
    endUs: clip.endUs,
    timelineStartUs: timelineStartUs,
    transform: withTransforms ? clip.transform : ClipTransform.identity,
    volume: videoMuted ? 0.0 : clip.volume,
    isImage: clip.isImage,
    fades: clip.fades,
    speed: clip.speed,
    filter: clip.filter,
    adjust: clip.adjust,
    spans: spans,
  );

  final ClipTransform transform;
  final bool isImage;

  /// Zoom and blur at its ends, from its transitions.
  final TransitionSpans spans;

  /// Id of the color filter drawn on the item, or null.
  final String? filter;

  /// Color adjustments drawn on top of the [filter].
  final ClipAdjust adjust;

  /// The LUT asset of [filter], as the engine takes it.
  String? get lutAsset => switch (filter) {
    blurFilterId || null => null,
    final id => filterLutAsset(id),
  };

  /// Whether [filter] blurs the whole item.
  bool get steadyBlur => filter == blurFilterId;

  @override
  bool canMergeWith(PlaybackItem next, {bool withTransforms = false}) =>
      next is VisualPlaybackItem &&
      !isImage &&
      !next.isImage &&
      super.canMergeWith(next) &&
      // A zoom or blur reaching the cut keeps them apart.
      spans.zoom.outUs == 0 &&
      spans.blur.outUs == 0 &&
      next.spans.zoom.inUs == 0 &&
      next.spans.blur.inUs == 0 &&
      filter == next.filter &&
      adjust == next.adjust &&
      (!withTransforms || transform == next.transform);

  @override
  VisualPlaybackItem withVolume(double volume) => VisualPlaybackItem(
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    startUs: startUs,
    endUs: endUs,
    timelineStartUs: timelineStartUs,
    transform: transform,
    volume: volume,
    isImage: isImage,
    fades: fades,
    speed: speed,
    filter: filter,
    adjust: adjust,
    spans: spans,
  );

  @override
  VisualPlaybackItem cutAt(
    SourceUs endUs, {
    required int fadeOutUs,
    int rampOutUs = 0,
    double rampOutSpeed = 1,
    int rampOutFadeUs = 0,
    TransitionSpans endSpans = TransitionSpans.none,
  }) {
    final look = _cutLook(
      endUs,
      fadeOutUs,
      rampOutUs,
      rampOutSpeed,
      rampOutFadeUs,
    );
    return VisualPlaybackItem(
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: startUs,
      endUs: endUs,
      timelineStartUs: timelineStartUs,
      transform: transform,
      volume: volume,
      isImage: isImage,
      fades: look.fades,
      speed: look.speed,
      filter: filter,
      adjust: adjust,
      spans: spans.joinedWithEndOf(endSpans),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VisualPlaybackItem &&
      _sameBase(other) &&
      other.transform == transform &&
      other.isImage == isImage &&
      other.filter == filter &&
      other.adjust == adjust &&
      other.spans == spans;

  @override
  int get hashCode => Object.hash(
    sourceUri,
    startUs,
    endUs,
    timelineStartUs,
    transform,
    volume,
    isImage,
    fades,
    speed,
    filter,
    adjust,
    spans,
  );
}

/// The sound of a source on the audio row: nothing to place or color.
class AudioPlaybackItem extends PlaybackItem {
  const AudioPlaybackItem({
    required super.sourceUri,
    required super.sourceDurationUs,
    required super.startUs,
    required super.endUs,
    required super.timelineStartUs,
    super.volume,
    super.fades,
    super.speed,
  });

  /// The item that plays [audio], at its own start on the timeline.
  factory AudioPlaybackItem.fromClip(AudioClip audio) => AudioPlaybackItem(
    sourceUri: audio.sourceUri,
    sourceDurationUs: audio.sourceDurationUs,
    startUs: audio.startUs,
    endUs: audio.endUs,
    timelineStartUs: audio.timelineStartUs,
    volume: audio.volume,
    fades: audio.fades,
    speed: audio.speed,
  );

  @override
  bool canMergeWith(PlaybackItem next, {bool withTransforms = false}) =>
      next is AudioPlaybackItem &&
      // A gap between audios keeps them apart.
      timelineStartUs + durationUs == next.timelineStartUs &&
      super.canMergeWith(next);

  @override
  AudioPlaybackItem withVolume(double volume) => AudioPlaybackItem(
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    startUs: startUs,
    endUs: endUs,
    timelineStartUs: timelineStartUs,
    volume: volume,
    fades: fades,
    speed: speed,
  );

  @override
  AudioPlaybackItem cutAt(
    SourceUs endUs, {
    required int fadeOutUs,
    int rampOutUs = 0,
    double rampOutSpeed = 1,
    int rampOutFadeUs = 0,
    TransitionSpans endSpans = TransitionSpans.none,
  }) {
    final look = _cutLook(
      endUs,
      fadeOutUs,
      rampOutUs,
      rampOutSpeed,
      rampOutFadeUs,
    );
    return AudioPlaybackItem(
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: startUs,
      endUs: endUs,
      timelineStartUs: timelineStartUs,
      volume: volume,
      fades: look.fades,
      speed: look.speed,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioPlaybackItem && _sameBase(other);

  @override
  int get hashCode => Object.hash(
    sourceUri,
    startUs,
    endUs,
    timelineStartUs,
    volume,
    fades,
    speed,
  );
}
