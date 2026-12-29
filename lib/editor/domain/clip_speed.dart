import 'media_time.dart';
import 'speed_curve.dart';

/// Slowest and fastest a clip can play.
const minClipSpeed = 0.25;
const maxClipSpeed = 4.0;

/// How fast a clip plays: its general speed ([base]) and the ramps at its
/// start and end, in timeline time (see [SpeedCurve]); a ramp length of 0
/// means no ramp. The ramp in goes from [rampInStartSpeed] (1x, unless the
/// clip is the second part of a split inside a ramp) to [rampInSpeed], and
/// the ramp out from the body speed to [rampOutSpeed]. The ramp in's speed
/// takes priority over [base] for the body of the clip.
///
/// Immutable; the curve of a range of the source comes from [curveFor].
class ClipSpeed {
  const ClipSpeed({
    this.base = 1,
    this.rampInUs = 0,
    this.rampInSpeed = 1,
    this.rampInStartSpeed = 1,
    this.rampOutUs = 0,
    this.rampOutSpeed = 1,
  });

  /// Plain 1x, no ramps.
  static const none = ClipSpeed();

  /// The clip's general speed.
  final double base;
  final int rampInUs;
  final double rampInSpeed;
  final double rampInStartSpeed;
  final int rampOutUs;
  final double rampOutSpeed;

  bool get hasRamps => rampInUs > 0 || rampOutUs > 0;

  /// Speed of the middle of the clip.
  double get bodySpeed => rampInUs > 0 ? rampInSpeed : base;

  /// Whether every speed and length is in range.
  bool get isInRange =>
      base >= minClipSpeed &&
      base <= maxClipSpeed &&
      rampInUs >= 0 &&
      rampOutUs >= 0 &&
      _inRange(rampInSpeed) &&
      _inRange(rampInStartSpeed) &&
      _inRange(rampOutSpeed);

  static bool _inRange(double speed) =>
      speed >= minClipSpeed && speed <= maxClipSpeed;

  /// Whether the ramps use no more than a range of [sourceSpanUs] of source
  /// (one microsecond of rounding allowed).
  bool fitsIn(SourceUs sourceSpan) =>
      SpeedCurve.rampsSourceUs(
        speed: base,
        inUs: rampInUs,
        inSpeed: rampInSpeed,
        inStartSpeed: rampInStartSpeed,
        outUs: rampOutUs,
        outSpeed: rampOutSpeed,
      ) <=
      sourceSpan.us + 1;

  /// The speed curve of a range of [sourceSpanUs] of the source.
  SpeedCurve curveFor(SourceUs sourceSpan) => SpeedCurve(
    sourceSpan: sourceSpan,
    speed: base,
    rampInUs: rampInUs,
    rampInSpeed: rampInSpeed,
    rampInStartSpeed: rampInStartSpeed,
    rampOutUs: rampOutUs,
    rampOutSpeed: rampOutSpeed,
  );

  /// The same speed with ramps shortened in the same proportion until they
  /// fit in [sourceSpanUs]; a ramp that is off keeps no speed.
  ClipSpeed fitTo(SourceUs sourceSpan) {
    final (rampIn, rampOut) = SpeedCurve.clampRamps(
      sourceSpan: sourceSpan,
      speed: base,
      inUs: rampInUs,
      inSpeed: rampInSpeed,
      inStartSpeed: rampInStartSpeed,
      outUs: rampOutUs,
      outSpeed: rampOutSpeed,
    );
    return ClipSpeed(
      base: base,
      rampInUs: rampIn,
      rampInSpeed: rampIn > 0 ? rampInSpeed : 1,
      rampInStartSpeed: rampIn > 0 ? rampInStartSpeed : 1,
      rampOutUs: rampOut,
      rampOutSpeed: rampOut > 0 ? rampOutSpeed : 1,
    );
  }

  /// The speed of what is left of a range of [sourceSpanUs] once its first
  /// [offsetUs] of timeline are cut off: it goes on from the speed the cut
  /// falls on. A cut inside the ramp in leaves the rest of the ramp, started
  /// at that speed, so the remaining length does not change.
  ClipSpeed tailFrom(TimelineUs offset, SourceUs sourceSpan) {
    final offsetUs = offset.us;
    final curve = curveFor(sourceSpan);
    final cutSpeed = curve.speedAt(offsetUs);
    final inRampIn = curve.rampInUs > 0 && offsetUs < curve.rampInUs;
    final inRampOut =
        curve.rampOutUs > 0 && offsetUs > curve.duration.us - curve.rampOutUs;
    return copyWith(
      base: inRampOut ? cutSpeed : curve.bodySpeed,
      rampInUs: inRampIn ? curve.rampInUs - offsetUs : 0,
      rampInSpeed: curve.rampInSpeed,
      rampInStartSpeed: inRampIn ? cutSpeed : 1,
      rampOutUs: inRampOut ? curve.duration.us - offsetUs : curve.rampOutUs,
    );
  }

  ClipSpeed copyWith({
    double? base,
    int? rampInUs,
    double? rampInSpeed,
    double? rampInStartSpeed,
    int? rampOutUs,
    double? rampOutSpeed,
  }) => ClipSpeed(
    base: base ?? this.base,
    rampInUs: rampInUs ?? this.rampInUs,
    rampInSpeed: rampInSpeed ?? this.rampInSpeed,
    rampInStartSpeed: rampInStartSpeed ?? this.rampInStartSpeed,
    rampOutUs: rampOutUs ?? this.rampOutUs,
    rampOutSpeed: rampOutSpeed ?? this.rampOutSpeed,
  );

  @override
  bool operator ==(Object other) =>
      other is ClipSpeed &&
      other.base == base &&
      other.rampInUs == rampInUs &&
      other.rampInSpeed == rampInSpeed &&
      other.rampInStartSpeed == rampInStartSpeed &&
      other.rampOutUs == rampOutUs &&
      other.rampOutSpeed == rampOutSpeed;

  @override
  int get hashCode => Object.hash(
    base,
    rampInUs,
    rampInSpeed,
    rampInStartSpeed,
    rampOutUs,
    rampOutSpeed,
  );
}
