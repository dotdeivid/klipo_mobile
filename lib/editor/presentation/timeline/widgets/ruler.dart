import 'package:material_ui/material_ui.dart';

import '../../../../core/time/time_format.dart';
import '../ruler_steps.dart';
import '../timeline_constants.dart';

/// Time marks along the strip: a labelled mark every few seconds and dots
/// between them, spaced for the current zoom. [fromPx] is the timeline x
/// of the painter's left edge.
class RulerPainter extends CustomPainter {
  RulerPainter({
    required this.fromPx,
    required this.pxPerSecond,
    required this.color,
  });

  static const _maxCachedLabels = 256;

  /// Laid-out labels, so painting only draws them. Bounded: a long timeline
  /// at a fine zoom has many distinct timecodes.
  static final Map<(int, int), TextPainter> _labels = {};

  final double fromPx;
  final double pxPerSecond;
  final Color color;

  TextPainter _label(int seconds) {
    final key = (seconds, color.toARGB32());
    final cached = _labels[key];
    if (cached != null) return cached;
    if (_labels.length >= _maxCachedLabels) {
      _labels.remove(_labels.keys.first)?.dispose();
    }
    return _labels[key] = TextPainter(
      text: TextSpan(
        text: formatTimecode(seconds * Duration.microsecondsPerSecond),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final stepSeconds = RulerSteps.labelStepSeconds(pxPerSecond);
    final labelPx = stepSeconds * pxPerSecond;
    final dotPx = labelPx / (RulerSteps.dotsPerLabel + 1);
    final dot = Paint()
      ..color = color.withValues(alpha: TimelineMetrics.rulerDotAlpha);
    final first = (fromPx / dotPx).floor();
    final last = ((fromPx + size.width) / dotPx).ceil();
    for (var i = first; i <= last; i++) {
      final x = i * dotPx - fromPx;
      if (x < 0 || x > size.width) continue;
      if (i % (RulerSteps.dotsPerLabel + 1) == 0) {
        final seconds = i ~/ (RulerSteps.dotsPerLabel + 1) * stepSeconds;
        final text = _label(seconds);
        text.paint(
          canvas,
          Offset(x - text.width / 2, (size.height - text.height) / 2),
        );
      } else {
        canvas.drawCircle(Offset(x, size.height / 2), 1.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(RulerPainter old) =>
      old.fromPx != fromPx ||
      old.pxPerSecond != pxPerSecond ||
      old.color != color;
}
