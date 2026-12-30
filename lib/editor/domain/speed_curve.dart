import 'dart:math' as math;

import 'media_time.dart';

/// Length of the transition between a speed effect's chosen speed and the
/// clip's general speed (it shrinks when the clip is too short for it).
const speedFadeUs = 1000000;

/// How a clip's speed varies along it. The body always plays at the clip's
/// general [speed]; the speed effects only govern their own seconds.
///
/// A ramp in starts the clip at [rampInSpeed], holds it for [rampInUs] of
/// timeline, then goes linearly to [speed] over [rampInFadeUs]. A ramp out
/// goes linearly from [speed] to [rampOutSpeed] over [rampOutFadeUs] and
/// holds it for the last [rampOutUs]. A ramp is off when both its hold and
/// its transition are 0. (A part of a split inside a ramp has what is left
/// of it: a transition from the speed of the cut, with no hold.)
///
/// The curve is a chain of linear pieces (hold, transition, body, ...). The
/// source use of a piece of length D from a to b is D * (a + b) / 2, and the
/// body takes whatever source the others leave.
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
    int? rampInFadeUs,
    int rampOutUs = 0,
    this.rampOutSpeed = 1,
    int? rampOutFadeUs,
  }) : sourceSpanUs = sourceSpan.us,
       rampInUs = math.max(0, rampInUs),
       rampOutUs = math.max(0, rampOutUs),
       rampInFadeUs = math.max(
         0,
         rampInFadeUs ?? (rampInUs > 0 ? speedFadeUs : 0),
       ),
       rampOutFadeUs = math.max(
         0,
         rampOutFadeUs ?? (rampOutUs > 0 ? speedFadeUs : 0),
       );

  /// Longest step of the engine's stepped ramps.
  static const stepUs = 100000;

  /// Length of the clip's range of the source, in plain microseconds (the
  /// curve's own maths is unit-less).
  final int sourceSpanUs;

  SourceUs get sourceSpan => SourceUs(sourceSpanUs);

  /// The clip's general speed.
  final double speed;

  /// How long the ramp in holds [rampInSpeed], then the transition to
  /// [speed].
  final int rampInUs;
  final double rampInSpeed;
  final int rampInFadeUs;

  /// The transition from [speed] to [rampOutSpeed], then how long it is
  /// held.
  final int rampOutUs;
  final double rampOutSpeed;
  final int rampOutFadeUs;

  bool get hasRampIn => rampInUs > 0 || rampInFadeUs > 0;
  bool get hasRampOut => rampOutUs > 0 || rampOutFadeUs > 0;
  bool get hasRamps => hasRampIn || hasRampOut;

  /// Speed of the middle of the clip: always the general speed.
  double get bodySpeed => speed;

  late final List<_Piece> _pieces = _buildPieces();

  List<_Piece> _buildPieces() {
    final start = <_Piece>[
      if (rampInUs > 0) _Piece(rampInUs.toDouble(), rampInSpeed, rampInSpeed),
      if (rampInFadeUs > 0) _Piece(rampInFadeUs.toDouble(), rampInSpeed, speed),
    ];
    final end = <_Piece>[
      if (rampOutFadeUs > 0)
        _Piece(rampOutFadeUs.toDouble(), speed, rampOutSpeed),
      if (rampOutUs > 0)
        _Piece(rampOutUs.toDouble(), rampOutSpeed, rampOutSpeed),
    ];
    final used = [...start, ...end].fold<double>(0, (s, p) => s + p.source);
    final body = math.max(0.0, sourceSpanUs - used);
    return [...start, if (body > 0) _Piece(body / speed, speed, speed), ...end];
  }

  /// Source use of a ramp that holds [holdSpeed] for [holdUs] and changes
  /// over [fadeUs] between it and [speed].
  static double rampSourceUs({
    required double speed,
    required int holdUs,
    required double holdSpeed,
    required int fadeUs,
  }) => holdUs * holdSpeed + fadeUs * (holdSpeed + speed) / 2;

  /// The ramps that fit in a clip of [sourceSpan]: when their source use
  /// exceeds the span the transitions shrink first (together, in the same
  /// proportion), then the holds. Returns (in hold, in transition, out hold,
  /// out transition).
  static (int, int, int, int) fitRamps({
    required SourceUs sourceSpan,
    required double speed,
    required int inUs,
    required double inSpeed,
    required int inFadeUs,
    required int outUs,
    required double outSpeed,
    required int outFadeUs,
  }) {
    var holdIn = math.max(0, inUs);
    var holdOut = math.max(0, outUs);
    var fadeIn = math.max(0, inFadeUs);
    var fadeOut = math.max(0, outFadeUs);
    final holds = holdIn * inSpeed + holdOut * outSpeed;
    final fades =
        fadeIn * (inSpeed + speed) / 2 + fadeOut * (outSpeed + speed) / 2;
    final excess = holds + fades - sourceSpan.us;
    if (excess <= 0) return (holdIn, fadeIn, holdOut, fadeOut);
    if (excess <= fades + 1) {
      final scale = fades > 0 ? math.max(0.0, (fades - excess) / fades) : 0.0;
      fadeIn = (fadeIn * scale).floor();
      fadeOut = (fadeOut * scale).floor();
    } else {
      final scale = sourceSpan.us / holds;
      holdIn = (holdIn * scale).floor();
      holdOut = (holdOut * scale).floor();
      fadeIn = 0;
      fadeOut = 0;
    }
    return (holdIn, fadeIn, holdOut, fadeOut);
  }

  /// Longest ramp in hold (at [inSpeed]) next to a ramp out; the
  /// transitions give way first.
  static int maxRampInUs({
    required SourceUs sourceSpan,
    required double speed,
    required double inSpeed,
    required int outUs,
    required double outSpeed,
    required int outFadeUs,
  }) {
    final room =
        sourceSpan.us -
        rampSourceUs(
          speed: speed,
          holdUs: outUs,
          holdSpeed: outSpeed,
          fadeUs: outFadeUs,
        );
    return math.max(0, (room / inSpeed).floor());
  }

  /// Longest ramp out hold (at [outSpeed]) next to a ramp in.
  static int maxRampOutUs({
    required SourceUs sourceSpan,
    required double speed,
    required int inUs,
    required double inSpeed,
    required int inFadeUs,
    required double outSpeed,
  }) {
    final room =
        sourceSpan.us -
        rampSourceUs(
          speed: speed,
          holdUs: inUs,
          holdSpeed: inSpeed,
          fadeUs: inFadeUs,
        );
    return math.max(0, (room / outSpeed).floor());
  }

  /// Speed at [timelineUs] from the clip's start: what a cut there must
  /// carry on so both parts keep this curve.
  double speedAt(int timelineUs) {
    if (!hasRamps) return speed;
    var start = 0.0;
    for (final piece in _pieces) {
      if (timelineUs < start + piece.durationUs) {
        return piece.speedAt(timelineUs - start);
      }
      start += piece.durationUs;
    }
    return _pieces.last.to;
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
      _pieces.fold<double>(0, (sum, p) => sum + p.durationUs);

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
    if (sourceUs < 0) return sourceUs / _pieces.first.from;
    if (sourceUs > sourceSpanUs) {
      return _exactDurationUs + (sourceUs - sourceSpanUs) / _pieces.last.to;
    }
    return _timelineAtExact(sourceUs);
  }

  /// Inverse of [timelineOffsetOf].
  double sourceOffsetOf(double timelineUs) {
    if (!hasRamps) return timelineUs * speed;
    if (timelineUs < 0) return timelineUs * _pieces.first.from;
    final total = _exactDurationUs;
    if (timelineUs > total) {
      return sourceSpanUs + (timelineUs - total) * _pieces.last.to;
    }
    return _sourceAtExact(timelineUs);
  }

  double _sourceAtExact(double t) {
    var start = 0.0;
    var source = 0.0;
    for (final piece in _pieces) {
      if (t <= start + piece.durationUs) {
        return math.min(
          sourceSpanUs.toDouble(),
          source + piece.sourceAt(t - start),
        );
      }
      start += piece.durationUs;
      source += piece.source;
    }
    return sourceSpanUs.toDouble();
  }

  double _timelineAtExact(double s) {
    var start = 0.0;
    var source = 0.0;
    for (final piece in _pieces) {
      if (s <= source + piece.source) {
        return start + piece.timelineAt(s - source);
      }
      start += piece.durationUs;
      source += piece.source;
    }
    return start;
  }

  /// The curve as the engine plays it: consecutive pieces of constant
  /// [SpeedStep.speed], each [SpeedStep.sourceUs] long in source time.
  /// Transitions are cut in steps of at most [stepUs] of timeline, at the
  /// midpoint speed.
  List<SpeedStep> get steps {
    if (!hasRamps) return [SpeedStep(speed, sourceSpanUs.toDouble())];
    final result = <SpeedStep>[];
    for (final piece in _pieces) {
      if (piece.from == piece.to) {
        result.add(SpeedStep(piece.from, piece.source));
        continue;
      }
      final count = (piece.durationUs / stepUs).ceil();
      final stepLengthUs = piece.durationUs / count;
      for (var i = 0; i < count; i++) {
        final mid = piece.from + (piece.to - piece.from) * (i + 0.5) / count;
        result.add(SpeedStep(mid, stepLengthUs * mid));
      }
    }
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
  double get maxSpeed => hasRamps
      ? _pieces.fold<double>(
          speed,
          (m, p) => math.max(m, math.max(p.from, p.to)),
        )
      : speed;
}

/// A linear piece of the curve: [durationUs] of timeline going from [from]
/// to [to].
class _Piece {
  const _Piece(this.durationUs, this.from, this.to);

  final double durationUs;
  final double from;
  final double to;

  double get source => durationUs * (from + to) / 2;

  double speedAt(double t) =>
      durationUs <= 0 ? to : from + (to - from) * t / durationUs;

  /// Source covered by the first [t] of the piece.
  double sourceAt(double t) =>
      from * t + (to - from) * t * t / (2 * durationUs);

  /// Timeline taken by the first [s] of source of the piece: solves
  /// from t + (to - from) t^2 / (2 D) = s.
  double timelineAt(double s) {
    if (from == to) return s / from;
    final a = (to - from) / (2 * durationUs);
    return 2 * s / (from + math.sqrt(from * from + 4 * a * s));
  }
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
