import 'dart:math' as math;

import 'media_time.dart';
import 'speed_curve.dart';

/// Slowest and fastest a clip can play.
const minClipSpeed = 0.25;
const maxClipSpeed = 4.0;

/// How fast a clip plays: its general speed ([base]) and the speed effects at
/// its start and end, in timeline time (see [SpeedCurve]). The clip always
/// plays at [base] except during an effect: the ramp in starts at
/// [rampInSpeed], holds it for [rampInUs] and then goes back to [base] over
/// [rampInFadeUs]; the ramp out goes from [base] to [rampOutSpeed] over
/// [rampOutFadeUs] and holds it for the last [rampOutUs]. A hold of 0 means
/// no ramp (the transition then defaults to none too).
///
/// Immutable; the curve of a range of the source comes from [curveFor].
class ClipSpeed {
  const ClipSpeed({
    this.base = 1,
    this.rampInUs = 0,
    this.rampInSpeed = 1,
    int? rampInFadeUs,
    this.rampOutUs = 0,
    this.rampOutSpeed = 1,
    int? rampOutFadeUs,
  }) : rampInFadeUs = rampInFadeUs ?? (rampInUs > 0 ? speedFadeUs : 0),
       rampOutFadeUs = rampOutFadeUs ?? (rampOutUs > 0 ? speedFadeUs : 0);

  /// Plain 1x, no ramps.
  static const none = ClipSpeed();

  /// The clip's general speed.
  final double base;

  /// Ramp in: seconds held at [rampInSpeed], then seconds to go back to
  /// [base].
  final int rampInUs;
  final double rampInSpeed;
  final int rampInFadeUs;

  /// Ramp out: seconds to go from [base] to [rampOutSpeed], then seconds
  /// held at it.
  final int rampOutUs;
  final double rampOutSpeed;
  final int rampOutFadeUs;

  bool get hasRampIn => rampInUs > 0 || rampInFadeUs > 0;
  bool get hasRampOut => rampOutUs > 0 || rampOutFadeUs > 0;
  bool get hasRamps => hasRampIn || hasRampOut;

  /// Speed of the middle of the clip: the general one.
  double get bodySpeed => base;

  /// Whether every speed and length is in range.
  bool get isInRange =>
      base >= minClipSpeed &&
      base <= maxClipSpeed &&
      rampInUs >= 0 &&
      rampOutUs >= 0 &&
      rampInFadeUs >= 0 &&
      rampOutFadeUs >= 0 &&
      _inRange(rampInSpeed) &&
      _inRange(rampOutSpeed);

  static bool _inRange(double speed) =>
      speed >= minClipSpeed && speed <= maxClipSpeed;

  double get _usedSourceUs =>
      SpeedCurve.rampSourceUs(
        speed: base,
        holdUs: rampInUs,
        holdSpeed: rampInSpeed,
        fadeUs: rampInFadeUs,
      ) +
      SpeedCurve.rampSourceUs(
        speed: base,
        holdUs: rampOutUs,
        holdSpeed: rampOutSpeed,
        fadeUs: rampOutFadeUs,
      );

  /// Whether the ramps use no more than a range of [sourceSpan] of source
  /// (one microsecond of rounding allowed).
  bool fitsIn(SourceUs sourceSpan) => _usedSourceUs <= sourceSpan.us + 1;

  /// The speed curve of a range of [sourceSpan] of the source.
  SpeedCurve curveFor(SourceUs sourceSpan) => SpeedCurve(
    sourceSpan: sourceSpan,
    speed: base,
    rampInUs: rampInUs,
    rampInSpeed: rampInSpeed,
    rampInFadeUs: rampInFadeUs,
    rampOutUs: rampOutUs,
    rampOutSpeed: rampOutSpeed,
    rampOutFadeUs: rampOutFadeUs,
  );

  /// The same speed with the ramps shortened until they fit in [sourceSpan]:
  /// the transitions first, then the holds; a ramp that is off keeps no
  /// speed.
  ClipSpeed fitTo(SourceUs sourceSpan) {
    final (holdIn, fadeIn, holdOut, fadeOut) = SpeedCurve.fitRamps(
      sourceSpan: sourceSpan,
      speed: base,
      inUs: rampInUs,
      inSpeed: rampInSpeed,
      inFadeUs: rampInFadeUs,
      outUs: rampOutUs,
      outSpeed: rampOutSpeed,
      outFadeUs: rampOutFadeUs,
    );
    final inOn = holdIn > 0 || fadeIn > 0;
    final outOn = holdOut > 0 || fadeOut > 0;
    return ClipSpeed(
      base: base,
      rampInUs: holdIn,
      rampInSpeed: inOn ? rampInSpeed : 1,
      rampInFadeUs: fadeIn,
      rampOutUs: holdOut,
      rampOutSpeed: outOn ? rampOutSpeed : 1,
      rampOutFadeUs: fadeOut,
    );
  }

  /// The speed of what is left of a range of [sourceSpan] once its first
  /// [offset] of timeline are cut off: it goes on from the speed the cut
  /// falls on. A cut inside the ramp in's hold leaves the rest of the hold
  /// and the whole transition; one inside the transition leaves the rest of
  /// it, from the speed of the cut. A cut inside the ramp out leaves the
  /// rest of it, starting its transition at the speed of the cut.
  ClipSpeed tailFrom(TimelineUs offset, SourceUs sourceSpan) {
    final offsetUs = offset.us;
    final curve = curveFor(sourceSpan);
    final cutSpeed = curve.speedAt(offsetUs);
    final totalUs = curve.duration.us;
    final inEndUs = rampInUs + rampInFadeUs;
    final outStartUs = totalUs - rampOutUs - rampOutFadeUs;
    final inRampIn = hasRampIn && offsetUs < inEndUs;
    final inRampOut = hasRampOut && offsetUs > outStartUs;
    final inHold = inRampIn && offsetUs < rampInUs;
    final inOutHold = inRampOut && offsetUs >= totalUs - rampOutUs;
    return ClipSpeed(
      base: inRampOut ? cutSpeed : base,
      rampInUs: inHold ? rampInUs - offsetUs : 0,
      rampInSpeed: inHold
          ? rampInSpeed
          : inRampIn
          ? cutSpeed
          : 1,
      rampInFadeUs: inRampIn ? (inHold ? rampInFadeUs : inEndUs - offsetUs) : 0,
      rampOutUs: inRampOut
          ? math.min(rampOutUs, totalUs - offsetUs)
          : rampOutUs,
      rampOutSpeed: rampOutSpeed,
      rampOutFadeUs: inRampOut
          ? (inOutHold ? 0 : totalUs - rampOutUs - offsetUs)
          : rampOutFadeUs,
    );
  }

  /// The speed of what is left of a range once everything from [offset] of
  /// timeline on is cut off: the ramp in stays (a cut inside its transition
  /// ends it at the speed of the cut), a cut inside the ramp out keeps its
  /// start, ending at the speed of the cut, and one before it drops it.
  ClipSpeed headTo(TimelineUs offset, SourceUs sourceSpan) {
    final offsetUs = offset.us;
    final curve = curveFor(sourceSpan);
    final cutSpeed = curve.speedAt(offsetUs);
    final totalUs = curve.duration.us;
    final inEndUs = rampInUs + rampInFadeUs;
    final outStartUs = totalUs - rampOutUs - rampOutFadeUs;
    final inRampIn = hasRampIn && offsetUs < inEndUs;
    final inRampOut = hasRampOut && offsetUs > outStartUs;
    final inHold = inRampIn && offsetUs < rampInUs;
    final outHoldStartUs = totalUs - rampOutUs;
    final inOutHold = inRampOut && offsetUs >= outHoldStartUs;
    return ClipSpeed(
      // A cut inside the ramp in's transition ends it at the speed there.
      base: inRampIn && !inHold ? cutSpeed : base,
      rampInUs: inHold ? offsetUs : rampInUs,
      rampInSpeed: rampInSpeed,
      rampInFadeUs: inHold
          ? 0
          : inRampIn
          ? offsetUs - rampInUs
          : rampInFadeUs,
      rampOutUs: inOutHold ? offsetUs - outHoldStartUs : 0,
      rampOutSpeed: !inRampOut
          ? 1
          : inOutHold
          ? rampOutSpeed
          : cutSpeed,
      rampOutFadeUs: !inRampOut
          ? 0
          : inOutHold
          ? rampOutFadeUs
          : offsetUs - outStartUs,
    );
  }

  ClipSpeed copyWith({
    double? base,
    int? rampInUs,
    double? rampInSpeed,
    int? rampInFadeUs,
    int? rampOutUs,
    double? rampOutSpeed,
    int? rampOutFadeUs,
  }) => ClipSpeed(
    base: base ?? this.base,
    rampInUs: rampInUs ?? this.rampInUs,
    rampInSpeed: rampInSpeed ?? this.rampInSpeed,
    rampInFadeUs: _fadeFor(
      rampInUs,
      rampInFadeUs,
      this.rampInUs,
      this.rampInFadeUs,
    ),
    rampOutUs: rampOutUs ?? this.rampOutUs,
    rampOutSpeed: rampOutSpeed ?? this.rampOutSpeed,
    rampOutFadeUs: _fadeFor(
      rampOutUs,
      rampOutFadeUs,
      this.rampOutUs,
      this.rampOutFadeUs,
    ),
  );

  /// The transition of a ramp whose hold changes to [hold] (when given): the
  /// one asked for, the current one while the hold stays, none when the ramp
  /// goes off, the default one when it turns on.
  static int _fadeFor(int? hold, int? fade, int currentHold, int currentFade) {
    if (fade != null) return fade;
    if (hold == null || hold == currentHold) return currentFade;
    if (hold <= 0) return 0;
    return currentHold > 0 || currentFade > 0 ? currentFade : speedFadeUs;
  }

  @override
  bool operator ==(Object other) =>
      other is ClipSpeed &&
      other.base == base &&
      other.rampInUs == rampInUs &&
      other.rampInSpeed == rampInSpeed &&
      other.rampInFadeUs == rampInFadeUs &&
      other.rampOutUs == rampOutUs &&
      other.rampOutSpeed == rampOutSpeed &&
      other.rampOutFadeUs == rampOutFadeUs;

  @override
  int get hashCode => Object.hash(
    base,
    rampInUs,
    rampInSpeed,
    rampInFadeUs,
    rampOutUs,
    rampOutSpeed,
    rampOutFadeUs,
  );
}
