import 'package:flutter_test/flutter_test.dart';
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
        sourceSpanUs: span,
        speed: speed,
        rampInUs: rampIn,
        rampInSpeed: inSpeed,
        rampOutUs: rampOut,
        rampOutSpeed: outSpeed,
      );
      expect(curve.durationUs, duration, reason: entry.key);
      expect(curve.sourceAt(duration), span, reason: '${entry.key}: end');
      expect(curve.sourceAt(0), 0, reason: '${entry.key}: start');
      expect(
        curve.sourceAt(duration ~/ 2),
        closeTo(half, 2),
        reason: '${entry.key}: middle',
      );
      for (final fraction in [0.1, 0.33, 0.5, 0.9]) {
        final source = (span * fraction).round();
        expect(
          curve.sourceAt(curve.timelineAt(source)),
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
      sourceSpanUs: 2000000,
      speed: 3,
      inUs: 1000000,
      inSpeed: 3,
      outUs: 3000000,
      outSpeed: 1,
    );
    expect((rampIn, rampOut), (250000, 750000));
    expect(
      SpeedCurve.maxRampInUs(
        sourceSpanUs: 2000000,
        inSpeed: 3,
        outUs: 500000,
        outSpeed: 1,
      ),
      500000,
    );
  });
}
