import 'dart:math' as math;

import 'media_time.dart';

/// How a clip's speed varies along it. The body plays at [bodySpeed]: the
/// ramp in's speed when there is one, else the clip's general [speed]. A ramp
/// in goes linearly from [rampInStartSpeed] (1x unless it is the second part
/// of a split inside a ramp) to [rampInSpeed] over [rampInUs] of timeline at
/// the start; a ramp out goes from the body speed to [rampOutSpeed] over the
/// last [rampOutUs]. Specific settings (the ramps) override the general
/// speed. With no ramps the curve is the plain constant [speed].
///
/// Source use of a ramp of length D between speeds a and b is D * (a + b) / 2,
/// so the timeline duration of [sourceSpanUs] is
/// `din + dout + (span - din (v0 + vin) / 2 - dout (body + vout) / 2) / body`.
///
/// The engine plays the same curve as steps of at most [stepUs] of timeline
/// at the midpoint speed, which consumes exactly the same source per step
/// (see [steps]). This class is the only place the curve is computed: the
/// engine receives [stepStarts] and [durationUs] and only executes them.
class SpeedCurve {
  SpeedCurve({
    required SourceUs sourceSpan,
    required this.speed,
    int rampInUs = 0,
    this.rampInSpeed = 1,
    this.rampInStartSpeed = 1,
    int rampOutUs = 0,
    this.rampOutSpeed = 1,
  }) : sourceSpanUs = sourceSpan.us,
       rampInUs = math.max(0, rampInUs),
       rampOutUs = math.max(0, rampOutUs);

  /// Longest step of the engine's stepped ramps.
  static const stepUs = 100000;

  /// Length of the clip's range of the source, in plain microseconds (the
  /// curve's own maths is unit-less).
  final int sourceSpanUs;

  SourceUs get sourceSpan => SourceUs(sourceSpanUs);

  /// The clip's general speed.
  final double speed;
  final int rampInUs;
  final double rampInSpeed;

  /// Speed the ramp in starts from.
  final double rampInStartSpeed;
  final int rampOutUs;
  final double rampOutSpeed;

  bool get hasRamps => rampInUs > 0 || rampOutUs > 0;

  /// Speed of the middle of the clip.
  double get bodySpeed => rampInUs > 0 ? rampInSpeed : speed;

  /// Source consumed by the ramps.
  double get _inSourceUs => rampInUs * (rampInStartSpeed + rampInSpeed) / 2;
  double get _outSourceUs => rampOutUs * (bodySpeed + rampOutSpeed) / 2;

  /// Source use of ramps of [inUs] and [outUs] on a clip at [speed].
  static double rampsSourceUs({
    required double speed,
    required int inUs,
    required double inSpeed,
    double inStartSpeed = 1,
    required int outUs,
    required double outSpeed,
  }) {
    final body = inUs > 0 ? inSpeed : speed;
    return inUs * (inStartSpeed + inSpeed) / 2 + outUs * (body + outSpeed) / 2;
  }

  /// The ramps that fit in a clip of [sourceSpanUs]: both are shortened in the
  /// same proportion when their source use exceeds the span.
  static (int, int) clampRamps({
    required SourceUs sourceSpan,
    required double speed,
    required int inUs,
    required double inSpeed,
    double inStartSpeed = 1,
    required int outUs,
    required double outSpeed,
  }) {
    var rampIn = math.max(0, inUs);
    var rampOut = math.max(0, outUs);
    final used = rampsSourceUs(
      speed: speed,
      inUs: rampIn,
      inSpeed: inSpeed,
      inStartSpeed: inStartSpeed,
      outUs: rampOut,
      outSpeed: outSpeed,
    );
    if (used > sourceSpan.us) {
      final scale = sourceSpan.us / used;
      rampIn = (rampIn * scale).floor();
      rampOut = (rampOut * scale).floor();
    }
    return (rampIn, rampOut);
  }

  /// Longest ramp in (at [inSpeed]) next to a ramp out of [outUs].
  static int maxRampInUs({
    required SourceUs sourceSpan,
    required double inSpeed,
    double inStartSpeed = 1,
    required int outUs,
    required double outSpeed,
  }) {
    final room = sourceSpan.us - outUs * (inSpeed + outSpeed) / 2;
    return math.max(0, (2 * room / (inStartSpeed + inSpeed)).floor());
  }

  /// Longest ramp out (to [outSpeed]) next to a ramp in of [inUs].
  static int maxRampOutUs({
    required SourceUs sourceSpan,
    required double speed,
    required int inUs,
    required double inSpeed,
    double inStartSpeed = 1,
    required double outSpeed,
  }) {
    final body = inUs > 0 ? inSpeed : speed;
    final room = sourceSpan.us - inUs * (inStartSpeed + inSpeed) / 2;
    return math.max(0, (2 * room / (body + outSpeed)).floor());
  }

  /// Speed at [timelineUs] from the clip's start: what a cut there must
  /// carry on so both parts keep this curve.
  double speedAt(int timelineUs) {
    if (rampInUs > 0 && timelineUs < rampInUs) {
      return rampInStartSpeed +
          (rampInSpeed - rampInStartSpeed) * timelineUs / rampInUs;
    }
    final outStartUs = _exactDurationUs - rampOutUs;
    if (rampOutUs > 0 && timelineUs > outStartUs) {
      final progress = (timelineUs - outStartUs) / rampOutUs;
      return bodySpeed + (rampOutSpeed - bodySpeed) * math.min(1, progress);
    }
    return bodySpeed;
  }

  /// Length on the timeline.
  TimelineUs get duration {
    if (!hasRamps) {
      return TimelineUs(
        speed == 1 ? sourceSpanUs : (sourceSpanUs / speed).round(),
      );
    }
    return TimelineUs(_exactDurationUs.round());
  }

  double get _exactDurationUs =>
      rampInUs +
      rampOutUs +
      (sourceSpanUs - _inSourceUs - _outSourceUs) / bodySpeed;

  /// Source time, from the clip's start, covered by [timelineUs].
  SourceUs sourceAt(TimelineUs timeline) {
    final timelineUs = timeline.us;
    if (!hasRamps) {
      return SourceUs(speed == 1 ? timelineUs : (timelineUs * speed).round());
    }
    return SourceUs(
      _sourceAtExact(timelineUs.clamp(0, _exactDurationUs).toDouble()).round(),
    );
  }

  /// Timeline time taken by [sourceUs] from the clip's start.
  TimelineUs timelineAt(SourceUs source) {
    final sourceUs = source.us;
    if (!hasRamps) {
      return TimelineUs(speed == 1 ? sourceUs : (sourceUs / speed).round());
    }
    return TimelineUs(
      _timelineAtExact(sourceUs.clamp(0, sourceSpanUs).toDouble()).round(),
    );
  }

  /// Like [timelineAt] but unrounded and also outside the clip: before the
  /// start and after the end the curve goes on at its edge speed. This is how
  /// the timeline draws source time (thumbnails, trimmed-out media) and maps
  /// a dragged trim handle back to source.
  double timelineOffsetOf(double sourceUs) {
    if (!hasRamps) return sourceUs / speed;
    if (sourceUs < 0) return sourceUs / speedAt(0);
    if (sourceUs > sourceSpanUs) {
      final edge = rampOutUs > 0 ? rampOutSpeed : bodySpeed;
      return _exactDurationUs + (sourceUs - sourceSpanUs) / edge;
    }
    return _timelineAtExact(sourceUs);
  }

  /// Inverse of [timelineOffsetOf].
  double sourceOffsetOf(double timelineUs) {
    if (!hasRamps) return timelineUs * speed;
    if (timelineUs < 0) return timelineUs * speedAt(0);
    final total = _exactDurationUs;
    if (timelineUs > total) {
      final edge = rampOutUs > 0 ? rampOutSpeed : bodySpeed;
      return sourceSpanUs + (timelineUs - total) * edge;
    }
    return _sourceAtExact(timelineUs);
  }

  double _sourceAtExact(double t) {
    final total = _exactDurationUs;
    final outStart = total - rampOutUs;
    final body = bodySpeed;
    if (t < rampInUs) {
      return rampInStartSpeed * t +
          (rampInSpeed - rampInStartSpeed) * t * t / (2 * rampInUs);
    } else if (t <= outStart) {
      return _inSourceUs + body * (t - rampInUs);
    }
    final tau = t - outStart;
    return sourceSpanUs -
        _outSourceUs +
        body * tau +
        (rampOutSpeed - body) * tau * tau / (2 * rampOutUs);
  }

  double _timelineAtExact(double s) {
    final body = bodySpeed;
    final outSourceStart = sourceSpanUs - _outSourceUs;
    if (s < _inSourceUs) {
      // Solves v0 t + (vin - v0) t^2 / (2 din) = s.
      final v0 = rampInStartSpeed;
      final a = (rampInSpeed - v0) / (2 * rampInUs);
      return 2 * s / (v0 + math.sqrt(v0 * v0 + 4 * a * s));
    } else if (s <= outSourceStart) {
      return rampInUs + (s - _inSourceUs) / body;
    }
    // Solves body tau + (vout - body) tau^2 / (2 dout) = s - outSourceStart.
    final b = (rampOutSpeed - body) / (2 * rampOutUs);
    final rest = s - outSourceStart;
    final tau = 2 * rest / (body + math.sqrt(body * body + 4 * b * rest));
    return _exactDurationUs - rampOutUs + tau;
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

    ramp(rampInUs, rampInStartSpeed, rampInSpeed);
    final middleSource = sourceSpanUs - _inSourceUs - _outSourceUs;
    if (middleSource > 0) result.add(SpeedStep(bodySpeed, middleSource));
    ramp(rampOutUs, bodySpeed, rampOutSpeed);
    return result;
  }

  /// Where each step of [steps] starts, in source time from the start of
  /// the clip (the time base of the engine's speed provider), and its
  /// speed. Empty when there are no ramps: the plain [speed] applies. Steps
  /// shorter than a microsecond fold into the previous one.
  List<SpeedStepStart> get stepStarts {
    if (!hasRamps) return const [];
    final result = <SpeedStepStart>[];
    var cursorUs = 0.0;
    for (final step in steps) {
      final start = cursorUs.round();
      if (result.isEmpty || start > result.last.startUs) {
        result.add(SpeedStepStart(start, step.speed));
      }
      cursorUs += step.sourceUs;
    }
    return result;
  }

  /// Fastest speed anywhere along the clip.
  double get maxSpeed => math.max(
    bodySpeed,
    math.max(
      rampInUs > 0 ? math.max(rampInSpeed, rampInStartSpeed) : 0,
      rampOutUs > 0 ? rampOutSpeed : 0,
    ),
  );
}

/// Where a constant-speed step of the engine's speed provider starts.
class SpeedStepStart {
  const SpeedStepStart(this.startUs, this.speed);

  /// Source time from the start of the clip.
  final int startUs;
  final double speed;
}

/// A piece of a stepped speed curve: [sourceUs] of source at [speed].
class SpeedStep {
  const SpeedStep(this.speed, this.sourceUs);

  final double speed;
  final double sourceUs;
}

/// Speeds the slider stops at, from [minClipSpeed] to [maxClipSpeed].
const speedStops = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];

/// Index in [speedStops] of the stop closest to [speed].
int nearestSpeedStop(double speed) {
  var best = 0;
  for (var i = 1; i < speedStops.length; i++) {
    if ((speedStops[i] - speed).abs() < (speedStops[best] - speed).abs()) {
      best = i;
    }
  }
  return best;
}
