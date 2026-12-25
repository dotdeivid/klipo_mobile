import 'dart:math' as math;

/// How a clip's speed varies along it. The body plays at [bodySpeed]: the
/// ramp in's speed when there is one, else the clip's general [speed]. A ramp
/// in goes linearly from 1x to [rampInSpeed] over [rampInUs] of timeline at
/// the start; a ramp out goes from the body speed to [rampOutSpeed] over the
/// last [rampOutUs]. Specific settings (the ramps) override the general
/// speed. With no ramps the curve is the plain constant [speed].
///
/// Source use of a ramp of length D between speeds a and b is D * (a + b) / 2,
/// so the timeline duration of [sourceSpanUs] is
/// `din + dout + (span - din (1 + vin) / 2 - dout (body + vout) / 2) / body`.
///
/// The engine plays the same curve as steps of at most [stepUs] of timeline
/// at the midpoint speed, which consumes exactly the same source per step
/// (see [steps]); Kotlin's `SpeedCurve` mirrors this class.
class SpeedCurve {
  SpeedCurve({
    required this.sourceSpanUs,
    required this.speed,
    int rampInUs = 0,
    this.rampInSpeed = 1,
    int rampOutUs = 0,
    this.rampOutSpeed = 1,
  }) : rampInUs = math.max(0, rampInUs),
       rampOutUs = math.max(0, rampOutUs);

  /// Longest step of the engine's stepped ramps.
  static const stepUs = 100000;

  final int sourceSpanUs;

  /// The clip's general speed.
  final double speed;
  final int rampInUs;
  final double rampInSpeed;
  final int rampOutUs;
  final double rampOutSpeed;

  bool get hasRamps => rampInUs > 0 || rampOutUs > 0;

  /// Speed of the middle of the clip.
  double get bodySpeed => rampInUs > 0 ? rampInSpeed : speed;

  /// Source consumed by the ramps.
  double get _inSourceUs => rampInUs * (1 + rampInSpeed) / 2;
  double get _outSourceUs => rampOutUs * (bodySpeed + rampOutSpeed) / 2;

  /// Source use of ramps of [inUs] and [outUs] on a clip at [speed].
  static double rampsSourceUs({
    required double speed,
    required int inUs,
    required double inSpeed,
    required int outUs,
    required double outSpeed,
  }) {
    final body = inUs > 0 ? inSpeed : speed;
    return inUs * (1 + inSpeed) / 2 + outUs * (body + outSpeed) / 2;
  }

  /// The ramps that fit in a clip of [sourceSpanUs]: both are shortened in the
  /// same proportion when their source use exceeds the span.
  static (int, int) clampRamps({
    required int sourceSpanUs,
    required double speed,
    required int inUs,
    required double inSpeed,
    required int outUs,
    required double outSpeed,
  }) {
    var rampIn = math.max(0, inUs);
    var rampOut = math.max(0, outUs);
    final used = rampsSourceUs(
      speed: speed,
      inUs: rampIn,
      inSpeed: inSpeed,
      outUs: rampOut,
      outSpeed: outSpeed,
    );
    if (used > sourceSpanUs) {
      final scale = sourceSpanUs / used;
      rampIn = (rampIn * scale).floor();
      rampOut = (rampOut * scale).floor();
    }
    return (rampIn, rampOut);
  }

  /// Longest ramp in (at [inSpeed]) next to a ramp out of [outUs].
  static int maxRampInUs({
    required int sourceSpanUs,
    required double inSpeed,
    required int outUs,
    required double outSpeed,
  }) {
    final room = sourceSpanUs - outUs * (inSpeed + outSpeed) / 2;
    return math.max(0, (2 * room / (1 + inSpeed)).floor());
  }

  /// Longest ramp out (to [outSpeed]) next to a ramp in of [inUs].
  static int maxRampOutUs({
    required int sourceSpanUs,
    required double speed,
    required int inUs,
    required double inSpeed,
    required double outSpeed,
  }) {
    final body = inUs > 0 ? inSpeed : speed;
    final room = sourceSpanUs - inUs * (1 + inSpeed) / 2;
    return math.max(0, (2 * room / (body + outSpeed)).floor());
  }

  /// Speed at [timelineUs] from the clip's start: what a cut there must
  /// carry on so both parts keep this curve.
  double speedAt(int timelineUs) {
    if (rampInUs > 0 && timelineUs < rampInUs) {
      return 1 + (rampInSpeed - 1) * timelineUs / rampInUs;
    }
    final outStartUs = _exactDurationUs - rampOutUs;
    if (rampOutUs > 0 && timelineUs > outStartUs) {
      final progress = (timelineUs - outStartUs) / rampOutUs;
      return bodySpeed + (rampOutSpeed - bodySpeed) * math.min(1, progress);
    }
    return bodySpeed;
  }

  /// Length on the timeline.
  int get durationUs {
    if (!hasRamps) {
      return speed == 1 ? sourceSpanUs : (sourceSpanUs / speed).round();
    }
    return _exactDurationUs.round();
  }

  double get _exactDurationUs =>
      rampInUs +
      rampOutUs +
      (sourceSpanUs - _inSourceUs - _outSourceUs) / bodySpeed;

  /// Source time, from the clip's start, covered by [timelineUs].
  int sourceAt(int timelineUs) {
    if (!hasRamps) {
      return speed == 1 ? timelineUs : (timelineUs * speed).round();
    }
    final total = _exactDurationUs;
    final t = timelineUs.clamp(0, total).toDouble();
    final outStart = total - rampOutUs;
    final body = bodySpeed;
    final double source;
    if (t < rampInUs) {
      source = t + (rampInSpeed - 1) * t * t / (2 * rampInUs);
    } else if (t <= outStart) {
      source = _inSourceUs + body * (t - rampInUs);
    } else {
      final tau = t - outStart;
      source =
          sourceSpanUs -
          _outSourceUs +
          body * tau +
          (rampOutSpeed - body) * tau * tau / (2 * rampOutUs);
    }
    return source.round();
  }

  /// Timeline time taken by [sourceUs] from the clip's start.
  int timelineAt(int sourceUs) {
    if (!hasRamps) {
      return speed == 1 ? sourceUs : (sourceUs / speed).round();
    }
    final s = sourceUs.clamp(0, sourceSpanUs).toDouble();
    final body = bodySpeed;
    final outSourceStart = sourceSpanUs - _outSourceUs;
    final double t;
    if (s < _inSourceUs) {
      // Solves t + (vin - 1) t^2 / (2 din) = s.
      final a = (rampInSpeed - 1) / (2 * rampInUs);
      t = 2 * s / (1 + math.sqrt(1 + 4 * a * s));
    } else if (s <= outSourceStart) {
      t = rampInUs + (s - _inSourceUs) / body;
    } else {
      // Solves body tau + (vout - body) tau^2 / (2 dout) = s - outSourceStart.
      final b = (rampOutSpeed - body) / (2 * rampOutUs);
      final rest = s - outSourceStart;
      final tau = 2 * rest / (body + math.sqrt(body * body + 4 * b * rest));
      t = _exactDurationUs - rampOutUs + tau;
    }
    return t.round();
  }

  /// The curve as the engine plays it: consecutive pieces of constant
  /// [SpeedStep.speed], each [SpeedStep.sourceUs] long in source time. Ramps
  /// are cut in steps of at most [stepUs] of timeline, at the midpoint speed.
  List<SpeedStep> get steps {
    if (!hasRamps) return [SpeedStep(speed, sourceSpanUs.toDouble())];
    final result = <SpeedStep>[];
    void ramp(int lengthUs, double from, double to) {
      if (lengthUs <= 0) return;
      final count = (lengthUs / stepUs).ceil();
      final stepLengthUs = lengthUs / count;
      for (var i = 0; i < count; i++) {
        final mid = from + (to - from) * (i + 0.5) / count;
        result.add(SpeedStep(mid, stepLengthUs * mid));
      }
    }

    ramp(rampInUs, 1, rampInSpeed);
    final middleSource = sourceSpanUs - _inSourceUs - _outSourceUs;
    if (middleSource > 0) result.add(SpeedStep(bodySpeed, middleSource));
    ramp(rampOutUs, bodySpeed, rampOutSpeed);
    return result;
  }
}

/// A piece of a stepped speed curve: [sourceUs] of source at [speed].
class SpeedStep {
  const SpeedStep(this.speed, this.sourceUs);

  final double speed;
  final double sourceUs;
}
