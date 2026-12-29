import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/audio_levels.dart';
import '../../domain/media_time.dart';

/// The loudness of an audio drawn as bars rising from the bottom, for source
/// [fromUs] onwards at [pxPerUs]. Only [visibleFromPx]..[visibleToPx]
/// (relative to the widget) is drawn, so long audios at high zoom stay cheap.
class AudioWaveform extends ConsumerWidget {
  const AudioWaveform({
    super.key,
    required this.uri,
    required this.fromUs,
    required this.pxPerUs,
    required this.visibleFromPx,
    required this.visibleToPx,
    required this.color,
  });

  final String uri;
  final SourceUs fromUs;
  final double pxPerUs;
  final double visibleFromPx;
  final double visibleToPx;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(audioLevelsProvider(uri)).value;
    if (levels == null || levels.isEmpty) return const SizedBox.expand();
    return CustomPaint(
      size: Size.infinite,
      painter: _WaveformPainter(
        levels: levels,
        fromUs: fromUs.us,
        pxPerUs: pxPerUs,
        visibleFromPx: visibleFromPx,
        visibleToPx: visibleToPx,
        color: color,
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.levels,
    required this.fromUs,
    required this.pxPerUs,
    required this.visibleFromPx,
    required this.visibleToPx,
    required this.color,
  });

  static const _barPx = 2.0;
  static const _gapPx = 1.0;

  final Uint8List levels;
  final int fromUs;
  final double pxPerUs;
  final double visibleFromPx;
  final double visibleToPx;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const pitch = _barPx + _gapPx;
    final first = math.max(0.0, visibleFromPx / pitch).floor();
    final last = (math.min(size.width, visibleToPx) / pitch).ceil();
    for (var bar = first; bar < last; bar++) {
      final leftPx = bar * pitch;
      final fromStep = ((fromUs + leftPx / pxPerUs) / audioLevelStepUs).floor();
      final toStep = math.max(
        fromStep + 1,
        ((fromUs + (leftPx + pitch) / pxPerUs) / audioLevelStepUs).floor(),
      );
      if (fromStep >= levels.length) break;
      var peak = 0;
      for (
        var step = math.max(0, fromStep);
        step < math.min(toStep, levels.length);
        step++
      ) {
        peak = math.max(peak, levels[step]);
      }
      // A floor keeps silence visible as a thin line.
      final heightPx = math.max(1.0, peak / 255 * size.height);
      canvas.drawRect(
        Rect.fromLTWH(leftPx, size.height - heightPx, _barPx, heightPx),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      !identical(old.levels, levels) ||
      old.fromUs != fromUs ||
      old.pxPerUs != pxPerUs ||
      old.visibleFromPx != visibleFromPx ||
      old.visibleToPx != visibleToPx ||
      old.color != color;
}
