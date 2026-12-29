import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/speed_curve.dart';

void main() {
  test('speed curve maps durations and positions, ramps included', () {
    // (span, general speed, ramp in, its speed, ramp out, its speed,
    // expected duration, expected source at half of the duration).
    final cases = <String, (int, double, int, double, int, double, int, int)>{
      'constant 2x is the old division': (
        10000000, 2, 0, 1, 0, 1, 5000000, 5000000, //
      ),
      'constant 0.5x': (4000000, 0.5, 0, 1, 0, 1, 8000000, 2000000),
      // 2 s from 1x to 2x use 3 s: 2 + (10 - 3) / 2. It works at 1x.
      'ramp in at general 1x': (
        10000000, 1, 2000000, 2, 0, 1, 5500000, 4500000, //
      ),
      // 3 s of source on each side, 4 s left at 2x.
      'ramp in and out': (
        10000000, 1, 2000000, 2, 2000000, 1, 6000000, 5000000, //
      ),
      // The ramp in's 0.5x governs the body, not the general 2x.
      'ramp in overrides the general speed': (
        10000000, 2, 2000000, 0.5, 0, 1, 19000000, 5250000, //
      ),
      // No ramp in: the body is the general 2x, going out to 1x.
      'ramp out from the general speed': (
        10000000, 2, 0, 1, 2000000, 1, 5500000, 5500000, //
      ),
    };
    for (final entry in cases.entries) {
      final (span, speed, rampIn, inSpeed, rampOut, outSpeed, duration, half) =
          entry.value;
      final curve = SpeedCurve(
        sourceSpan: SourceUs(span),
        speed: speed,
        rampInUs: rampIn,
        rampInSpeed: inSpeed,
        rampOutUs: rampOut,
        rampOutSpeed: outSpeed,
      );
      expect(curve.duration.us, duration, reason: entry.key);
      expect(
        curve.sourceAt(TimelineUs(duration)).us,
        span,
        reason: '${entry.key}: end',
      );
      expect(
        curve.sourceAt(const TimelineUs(0)).us,
        0,
        reason: '${entry.key}: start',
      );
      expect(
        curve.sourceAt(TimelineUs(duration ~/ 2)).us,
        closeTo(half, 2),
        reason: '${entry.key}: middle',
      );
      for (final fraction in [0.1, 0.33, 0.5, 0.9]) {
        final source = (span * fraction).round();
        expect(
          curve.sourceAt(curve.timelineAt(SourceUs(source))).us,
          closeTo(source, 2),
          reason: '${entry.key}: source $source round trips',
        );
      }
      // The engine's steps consume the same source and last the same time.
      final steps = curve.steps;
      expect(
        steps.fold<double>(0, (sum, s) => sum + s.sourceUs),
        closeTo(span, 1),
        reason: '${entry.key}: steps cover the span',
      );
      expect(
        steps.fold<double>(0, (sum, s) => sum + s.sourceUs / s.speed),
        closeTo(duration, 2),
        reason: '${entry.key}: steps last as long',
      );
      expect(steps.length > 1, curve.hasRamps, reason: entry.key);
    }

    // Ramps that use more source than the clip has shrink together.
    final (rampIn, rampOut) = SpeedCurve.clampRamps(
      sourceSpan: SourceUs(2000000),
      speed: 3,
      inUs: 1000000,
      inSpeed: 3,
      outUs: 3000000,
      outSpeed: 1,
    );
    expect((rampIn, rampOut), (250000, 750000));
    expect(
      SpeedCurve.maxRampInUs(
        sourceSpan: SourceUs(2000000),
        inSpeed: 3,
        outUs: 500000,
        outSpeed: 1,
      ),
      500000,
    );

    // Steps as the engine used to derive them: a 250 ms ramp in (1x to 2x)
    // is 3 steps at the midpoint speeds, 97222 us of source apart, then the
    // body at 2x.
    final stepped = SpeedCurve(
      sourceSpan: SourceUs(1000000),
      speed: 1,
      rampInUs: 250000,
      rampInSpeed: 2,
    );
    expect(stepped.duration.us, 562500);
    expect(stepped.maxSpeed, 2);
    expect(
      [for (final s in stepped.stepStarts) s.startUs],
      [0, 97222, 222222, 375000],
    );
    expect(
      [for (final s in stepped.stepStarts) (s.speed * 1000).round()],
      [1167, 1500, 1833, 2000],
    );
    expect(
      SpeedCurve(sourceSpan: SourceUs(1000000), speed: 2).stepStarts,
      isEmpty,
      reason: 'no ramps: the plain speed applies',
    );

    // A ramp in that starts at 1.5x (second part of a split inside a ramp):
    // 1 s from 1.5x to 2x uses 1.75 s of source, the other 1.25 s run at 2x.
    final resumed = SpeedCurve(
      sourceSpan: SourceUs(3000000),
      speed: 1,
      rampInUs: 1000000,
      rampInSpeed: 2,
      rampInStartSpeed: 1.5,
    );
    expect(resumed.duration.us, 1625000);
    expect(resumed.sourceAt(const TimelineUs(1000000)).us, 1750000);
    expect(resumed.speedAt(0), 1.5);
    expect(
      resumed.sourceAt(resumed.timelineAt(const SourceUs(500000))).us,
      closeTo(500000, 2),
    );
    expect(
      resumed.steps.fold<double>(0, (sum, s) => sum + s.sourceUs / s.speed),
      closeTo(1625000, 2),
    );
  });

  test('curve offsets map source and timeline, also outside the clip', () {
    // (curve, source offset, expected timeline offset).
    final plain = SpeedCurve(sourceSpan: SourceUs(10000000), speed: 2);
    // 2 s ramp 1x -> 2x uses 3 s; then 2x; then 2 s ramp 2x -> 1x.
    final ramped = SpeedCurve(
      sourceSpan: SourceUs(10000000),
      speed: 1,
      rampInUs: 2000000,
      rampInSpeed: 2,
      rampOutUs: 2000000,
      rampOutSpeed: 1,
    );
    final cases = [
      (plain, 4000000.0, 2000000.0),
      (plain, -2000000.0, -1000000.0),
      (plain, 12000000.0, 6000000.0),
      (ramped, 3000000.0, 2000000.0),
      (ramped, 5000000.0, 3000000.0),
      (ramped, -1000000.0, -1000000.0),
      (ramped, 11000000.0, 7000000.0),
    ];
    for (final (curve, source, timeline) in cases) {
      expect(curve.timelineOffsetOf(source), closeTo(timeline, 1));
      expect(curve.sourceOffsetOf(timeline), closeTo(source, 1));
    }
  });
}
