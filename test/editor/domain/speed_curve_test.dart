import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip_speed.dart';
import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/speed_curve.dart';

void main() {
  test('speed curve: effects last their seconds, then back to general', () {
    // (name, span, speed effects, expected duration, speeds expected at given
    // timeline seconds).
    final cases =
        <String, (int, ClipSpeed, int, Map<double, double> /* s -> speed */)>{
          'constant 2x is the old division': (
            10000000,
            const ClipSpeed(base: 2),
            5000000,
            {},
          ),
          // 2.9 s at 0.5x use 1.45 s, the 1 s transition 0.75 s; the other
          // 17.8 s of a 20 s clip play at 1x.
          'start: hold 2.9 s at 0.5x then back to 1x': (
            20000000,
            const ClipSpeed(rampInUs: 2900000, rampInSpeed: 0.5),
            21700000,
            {1.0: 0.5, 2.9: 0.5, 3.4: 0.75, 4.0: 1.0, 10.0: 1.0},
          ),
          'end: 1x then down to 0.5x held for 2.9 s': (
            20000000,
            const ClipSpeed(rampOutUs: 2900000, rampOutSpeed: 0.5),
            21700000,
            {10.0: 1.0, 17.7: 1.0, 18.3: 0.75, 18.8: 0.5, 21.0: 0.5},
          ),
          // Body at 2x: 1 s at 1x + 1.5 s transition in, 1.25 s transition +
          // 0.5 s at 0.5x out; 5.75 s of source left at 2x.
          'both ends over a 2x body': (
            10000000,
            const ClipSpeed(
              base: 2,
              rampInUs: 1000000,
              rampInSpeed: 1,
              rampOutUs: 1000000,
              rampOutSpeed: 0.5,
            ),
            6875000,
            {0.5: 1.0, 3.0: 2.0, 6.5: 0.5},
          ),
        };
    for (final MapEntry(key: name, value: (span, speed, duration, speeds))
        in cases.entries) {
      final curve = speed.curveFor(SourceUs(span));
      expect(curve.duration.us, duration, reason: name);
      expect(curve.sourceAt(TimelineUs(duration)).us, span, reason: name);
      expect(curve.sourceAt(const TimelineUs(0)).us, 0, reason: name);
      for (final MapEntry(:key, :value) in speeds.entries) {
        expect(
          curve.speedAt((key * 1000000).round()),
          closeTo(value, 1e-6),
          reason: '$name: speed at ${key}s',
        );
      }
      for (final fraction in [0.1, 0.33, 0.5, 0.9]) {
        final source = (span * fraction).round();
        expect(
          curve.sourceAt(curve.timelineAt(SourceUs(source))).us,
          closeTo(source, 2),
          reason: '$name: source $source round trips',
        );
      }
      // The engine's steps consume the same source and last the same time.
      final steps = curve.steps;
      expect(
        steps.fold<double>(0, (sum, s) => sum + s.sourceUs),
        closeTo(span, 1),
        reason: '$name: steps cover the span',
      );
      expect(
        steps.fold<double>(0, (sum, s) => sum + s.sourceUs / s.speed),
        closeTo(duration, 2),
        reason: '$name: steps last as long',
      );
      expect(steps.length > 1, curve.hasRamps, reason: name);
    }

    // Too short for the effect: the transition shrinks first, then the hold,
    // and the clip is still fully covered.
    final fitted = const ClipSpeed(
      rampInUs: 400000,
      rampInSpeed: 2,
      rampOutUs: 3000000,
      rampOutSpeed: 2,
    ).fitTo(SourceUs(1000000));
    expect(fitted.fitsIn(SourceUs(1000000)), isTrue);
    expect(fitted.rampInFadeUs < speedFadeUs, isTrue, reason: 'fade shrinks');
    expect(
      fitted
          .curveFor(SourceUs(1000000))
          .sourceAt(fitted.curveFor(SourceUs(1000000)).duration)
          .us,
      1000000,
    );
    final holds = const ClipSpeed(
      rampInUs: 3000000,
      rampInSpeed: 2,
    ).fitTo(SourceUs(2000000));
    expect((holds.rampInUs, holds.rampInFadeUs), (1000000, 0));

    // A cut inside the hold, the transition or the end ramp: both parts keep
    // the curve (lengths add up, speeds continue at the cut).
    const whole = ClipSpeed(
      rampInUs: 2000000,
      rampInSpeed: 0.5,
      rampOutUs: 1500000,
      rampOutSpeed: 2,
    );
    final span = SourceUs(10000000);
    final curve = whole.curveFor(span);
    for (final cutS in [1.0, 2.5, 6.0, 8.0, 9.2]) {
      final cut = TimelineUs((cutS * 1000000).round());
      final cutSource = curve.sourceAt(cut);
      final head = whole.headTo(cut, span).curveFor(cutSource);
      final tail = whole.tailFrom(cut, span).curveFor(span - cutSource);
      expect(
        head.duration.us + tail.duration.us,
        closeTo(curve.duration.us, 3),
        reason: 'cut at $cutS s: lengths add up',
      );
      expect(
        head.speedAt(head.duration.us - 1),
        closeTo(curve.speedAt(cut.us), 0.01),
        reason: 'cut at $cutS s: head ends at the speed of the cut',
      );
      expect(
        tail.speedAt(0),
        closeTo(curve.speedAt(cut.us), 0.01),
        reason: 'cut at $cutS s: tail starts at the speed of the cut',
      );
      expect(
        tail.speedAt(tail.duration.us ~/ 2),
        closeTo(curve.speedAt(cut.us + tail.duration.us ~/ 2), 0.01),
        reason: 'cut at $cutS s: tail follows the curve',
      );
    }

    // Steps the engine plays: a 250 ms fade (2x to 1x) is 3 steps at the
    // midpoint speeds; no ramps means the plain speed.
    final stepped = const ClipSpeed(
      rampInUs: 0,
      rampInFadeUs: 250000,
      rampInSpeed: 2,
    ).curveFor(SourceUs(1000000));
    expect(
      [for (final s in stepped.stepStarts) (s.speed * 1000).round()],
      [1833, 1500, 1167, 1000],
    );
    expect(
      SpeedCurve(sourceSpan: SourceUs(1000000), speed: 2).stepStarts,
      isEmpty,
    );
    expect(stepped.maxSpeed, 2);
  });

  test('curve offsets map source and timeline, also outside the clip', () {
    // (curve, source offset, expected timeline offset).
    final plain = SpeedCurve(sourceSpan: SourceUs(10000000), speed: 2);
    // 1 s hold at 2x (2 s of source), 1 s from 2x to 1x (1.5 s), 4.5 s at 1x,
    // then 1 s from 1x to 2x (1.5 s) and the last 1 s held at 2x (2 s).
    final ramped = SpeedCurve(
      sourceSpan: SourceUs(10000000),
      speed: 1,
      rampInUs: 1000000,
      rampInSpeed: 2,
      rampOutUs: 1000000,
      rampOutSpeed: 2,
    );
    final cases = [
      (plain, 4000000.0, 2000000.0),
      (plain, -2000000.0, -1000000.0),
      (plain, 12000000.0, 6000000.0),
      (ramped, 1000000.0, 500000.0),
      (ramped, 3500000.0, 2000000.0),
      (ramped, 5500000.0, 4000000.0),
      (ramped, -1000000.0, -500000.0),
      (ramped, 12000000.0, 8000000.0),
    ];
    for (final (curve, source, timeline) in cases) {
      expect(curve.timelineOffsetOf(source), closeTo(timeline, 1));
      expect(curve.sourceOffsetOf(timeline), closeTo(source, 1));
    }
  });
}
