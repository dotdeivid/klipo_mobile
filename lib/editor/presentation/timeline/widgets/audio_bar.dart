import 'package:material_ui/material_ui.dart';

import '../timeline_constants.dart';

/// An audio in the audio row: its name over its waveform on a colored bar.
/// [inset] keeps the name clear of the trim handle.
class AudioBar extends StatelessWidget {
  const AudioBar({
    required this.name,
    required this.inset,
    required this.waveform,
    super.key,
  });

  final String name;
  final double inset;
  final Widget waveform;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            top: 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
              child: waveform,
            ),
          ),
          Padding(
            padding: EdgeInsets.only(left: inset, right: 8, top: 3),
            child: Row(
              children: [
                Icon(
                  Icons.music_note,
                  size: 12,
                  color: scheme.onTertiaryContainer,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a clip's fades as dark wedges: from the bottom corner up to full
/// height where the fade in ends, and down again over the fade out.
class FadePainter extends CustomPainter {
  const FadePainter({required this.fadeInPx, required this.fadeOutPx});

  final double fadeInPx;
  final double fadeOutPx;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()
      ..color = Colors.black.withValues(alpha: TimelineMetrics.fadeShadeAlpha);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    if (fadeInPx > 0) {
      final wedge = Path()
        ..moveTo(0, 0)
        ..lineTo(fadeInPx, 0)
        ..lineTo(0, size.height)
        ..close();
      canvas
        ..drawPath(wedge, shade)
        ..drawLine(Offset(0, size.height), Offset(fadeInPx, 0), line);
    }
    if (fadeOutPx > 0) {
      final right = size.width;
      final wedge = Path()
        ..moveTo(right, 0)
        ..lineTo(right - fadeOutPx, 0)
        ..lineTo(right, size.height)
        ..close();
      canvas
        ..drawPath(wedge, shade)
        ..drawLine(
          Offset(right, size.height),
          Offset(right - fadeOutPx, 0),
          line,
        );
    }
  }

  @override
  bool shouldRepaint(FadePainter old) =>
      old.fadeInPx != fadeInPx || old.fadeOutPx != fadeOutPx;
}
