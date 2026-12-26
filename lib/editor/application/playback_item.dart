import 'dart:math' as math;

import '../../engine/generated/engine_api.g.dart'
    show AdjustMessage, ClipMessage, SpeedStepMessage;
import '../domain/clip_adjust.dart';
import '../domain/clip_fades.dart';
import '../domain/clip_filter.dart';
import '../domain/clip_speed.dart';
import '../domain/clip_transition.dart';
import '../domain/clip_transform.dart';
import '../domain/speed_curve.dart';

/// One item of the native playlist: a range of a source (or a picture),
/// where it starts on the timeline, its speed, the gain of its sound and
/// its fades (in timeline time).
class PlaybackItem {
  const PlaybackItem({
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    required this.timelineStartUs,
    this.transform = ClipTransform.identity,
    this.volume = 1,
    this.isImage = false,
    this.fades = ClipFades.none,
    this.speed = ClipSpeed.none,
    this.filter,
    this.adjust = ClipAdjust.neutral,
    this.spans = TransitionSpans.none,
  });

  final String sourceUri;
  final int sourceDurationUs;
  final int startUs;
  final int endUs;
  final int timelineStartUs;
  final ClipTransform transform;
  final double volume;
  final bool isImage;
  final ClipFades fades;
  final ClipSpeed speed;

  /// Zoom and blur at its ends, from its transitions.
  final TransitionSpans spans;

  /// Id of the color filter drawn on the item, or null.
  final String? filter;

  /// Color adjustments drawn on top of the [filter].
  final ClipAdjust adjust;

  /// The LUT asset of [filter], as the engine takes it.
  String? get lutAsset => switch (filter) {
    final id? => filterLutAsset(id),
    null => null,
  };

  /// Speed of the middle of the item (see [ClipSpeed.bodySpeed]).
  double get bodySpeed => speed.bodySpeed;

  /// Length on the timeline, after the [speed] and its ramps.
  int get durationUs => _curve(endUs).durationUs;

  /// Source time covered by [timelineUs] of this item.
  int sourceOffset(int timelineUs) => _curve(endUs).sourceAt(timelineUs);

  /// The speed curve of this item's range cut at [endUs].
  SpeedCurve _curve(int endUs) => speed.curveFor(endUs - startUs);

  /// The same item ending at [endUs] of its source, with [fadeOutUs] and the
  /// ramp out ([rampOutUs] to [rampOutSpeed]) at its new end; the fade in is
  /// shortened if it no longer fits.
  PlaybackItem cutAt(
    int endUs, {
    required int fadeOutUs,
    int rampOutUs = 0,
    double rampOutSpeed = 1,
    TransitionSpans endSpans = TransitionSpans.none,
  }) {
    final newSpeed = speed
        .copyWith(rampOutUs: rampOutUs, rampOutSpeed: rampOutSpeed)
        .fitTo(endUs - startUs);
    final length = newSpeed.curveFor(endUs - startUs).durationUs;
    final fadeOut = math.min(fadeOutUs, length);
    return PlaybackItem(
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: startUs,
      endUs: endUs,
      timelineStartUs: timelineStartUs,
      transform: transform,
      volume: volume,
      isImage: isImage,
      fades: ClipFades(
        inUs: math.min(fades.inUs, length - fadeOut),
        outUs: fadeOut,
      ),
      speed: newSpeed,
      filter: filter,
      adjust: adjust,
      spans: spans.joinedWithEndOf(endSpans),
    );
  }

  /// The message sent to the engine.
  ///
  /// The speed curve is computed here, not in the engine: it receives the
  /// timeline [durationUs], the fastest speed and, with ramps, the steps of
  /// constant speed it plays (see [SpeedCurve.stepStarts]).
  ClipMessage toMessage() {
    final curve = _curve(endUs);
    return ClipMessage(
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: startUs,
      endUs: endUs,
      volume: volume,
      scale: transform.scale,
      rotationDegrees: transform.rotationDegrees,
      offsetX: transform.offsetX,
      offsetY: transform.offsetY,
      isImage: isImage,
      fadeInUs: fades.inUs,
      fadeOutUs: fades.outUs,
      zoomInUs: spans.zoom.inUs,
      zoomOutUs: spans.zoom.outUs,
      blurInUs: spans.blur.inUs,
      blurOutUs: spans.blur.outUs,
      speed: speed.base,
      durationUs: curve.durationUs,
      maxSpeed: curve.maxSpeed,
      speedSteps: [
        for (final step in curve.stepStarts)
          SpeedStepMessage(startUs: step.startUs, speed: step.speed),
      ],
      timelineStartUs: timelineStartUs,
      lutAsset: lutAsset,
      adjust: adjustMessage,
    );
  }

  /// [adjust] as the engine takes it.
  AdjustMessage get adjustMessage => AdjustMessage(
    brightness: adjust.brightness,
    contrast: adjust.contrast,
    saturation: adjust.saturation,
    temperature: adjust.temperature,
    vignette: adjust.vignette,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackItem &&
      other.sourceUri == sourceUri &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.timelineStartUs == timelineStartUs &&
      other.transform == transform &&
      other.volume == volume &&
      other.isImage == isImage &&
      other.fades == fades &&
      other.speed == speed &&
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
