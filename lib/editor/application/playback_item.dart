import 'dart:math' as math;

import '../../engine/generated/engine_api.g.dart'
    show ClipMessage, SpeedStepMessage;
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
    this.fadeInUs = 0,
    this.fadeOutUs = 0,
    this.speed = 1,
    this.speedRampInUs = 0,
    this.speedRampInSpeed = 1,
    this.speedRampInStartSpeed = 1,
    this.speedRampOutUs = 0,
    this.speedRampOutSpeed = 1,
  });

  final String sourceUri;
  final int sourceDurationUs;
  final int startUs;
  final int endUs;
  final int timelineStartUs;
  final ClipTransform transform;
  final double volume;
  final bool isImage;
  final int fadeInUs;
  final int fadeOutUs;
  final double speed;
  final int speedRampInUs;
  final double speedRampInSpeed;
  final double speedRampInStartSpeed;
  final int speedRampOutUs;
  final double speedRampOutSpeed;

  /// Speed of the middle of the item (see [SpeedCurve.bodySpeed]).
  double get bodySpeed => speedRampInUs > 0 ? speedRampInSpeed : speed;

  /// Length on the timeline, after the [speed] and its ramps.
  int get durationUs => _curve(endUs).durationUs;

  /// Source time covered by [timelineUs] of this item.
  int sourceOffset(int timelineUs) => _curve(endUs).sourceAt(timelineUs);

  /// The speed curve of this item's range cut at [endUs].
  SpeedCurve _curve(int endUs, {int? rampOutUs, double? rampOutSpeed}) =>
      SpeedCurve(
        sourceSpanUs: endUs - startUs,
        speed: speed,
        rampInUs: speedRampInUs,
        rampInSpeed: speedRampInSpeed,
        rampInStartSpeed: speedRampInStartSpeed,
        rampOutUs: rampOutUs ?? speedRampOutUs,
        rampOutSpeed: rampOutSpeed ?? speedRampOutSpeed,
      );

  /// The same item ending at [endUs] of its source, with [fadeOutUs] and
  /// [speedRampOutUs] at its new end; the fade in is shortened if it no
  /// longer fits.
  PlaybackItem cutAt(
    int endUs, {
    required int fadeOutUs,
    int speedRampOutUs = 0,
    double speedRampOutSpeed = 1,
  }) {
    final (rampIn, rampOut) = SpeedCurve.clampRamps(
      sourceSpanUs: endUs - startUs,
      speed: speed,
      inUs: speedRampInUs,
      inSpeed: speedRampInSpeed,
      inStartSpeed: speedRampInStartSpeed,
      outUs: speedRampOutUs,
      outSpeed: speedRampOutSpeed,
    );
    final length = _curve(
      endUs,
      rampOutUs: rampOut,
      rampOutSpeed: speedRampOutSpeed,
    ).durationUs;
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
      fadeInUs: math.min(fadeInUs, length - fadeOut),
      fadeOutUs: fadeOut,
      speed: speed,
      speedRampInUs: rampIn,
      speedRampInSpeed: speedRampInSpeed,
      speedRampInStartSpeed: speedRampInStartSpeed,
      speedRampOutUs: rampOut,
      speedRampOutSpeed: speedRampOutSpeed,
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
      fadeInUs: fadeInUs,
      fadeOutUs: fadeOutUs,
      speed: speed,
      durationUs: curve.durationUs,
      maxSpeed: curve.maxSpeed,
      speedSteps: [
        for (final step in curve.stepStarts)
          SpeedStepMessage(startUs: step.startUs, speed: step.speed),
      ],
      timelineStartUs: timelineStartUs,
    );
  }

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
      other.fadeInUs == fadeInUs &&
      other.fadeOutUs == fadeOutUs &&
      other.speed == speed &&
      other.speedRampInUs == speedRampInUs &&
      other.speedRampInSpeed == speedRampInSpeed &&
      other.speedRampInStartSpeed == speedRampInStartSpeed &&
      other.speedRampOutUs == speedRampOutUs &&
      other.speedRampOutSpeed == speedRampOutSpeed;

  @override
  int get hashCode => Object.hash(
    sourceUri,
    startUs,
    endUs,
    timelineStartUs,
    transform,
    volume,
    isImage,
    fadeInUs,
    fadeOutUs,
    speed,
    speedRampInUs,
    speedRampInSpeed,
    speedRampInStartSpeed,
    speedRampOutUs,
    speedRampOutSpeed,
  );
}
