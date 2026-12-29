import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/lyrics_layout.dart';
import '../../editor/application/lyrics_scene.dart';
import '../../editor/application/lyrics_styles/lyrics_styles.dart';
import '../../editor/domain/lyrics.dart';
import '../../editor/domain/overlay.dart';

/// A short sample of lyrics in [style], looping on a dark square: the same
/// scene and painter the editor uses, fitted to the space it gets.
class LyricsStylePreview extends StatefulWidget {
  const LyricsStylePreview({required this.style, super.key});

  final LyricsStyle style;

  /// Sample lyrics with word timing, so each style shows its finest reveal.
  static const sampleLrc =
      '[00:00.60]<00:00.60>Tu <00:00.90>canción <00:01.40>acá\n'
      '[00:02.50]<00:02.50>palabra <00:03.00>por <00:03.40>palabra\n';
  static const loopUs = 5000000;

  /// Content in [style] with its usual font (see [LyricsContent.fontFor]).
  static LyricsContent sample(LyricsStyle style) => LyricsContent(
    lrc: sampleLrc,
    style: style,
    font: LyricsContent.fontFor(style),
  );

  @override
  State<LyricsStylePreview> createState() => _LyricsStylePreviewState();
}

class _LyricsStylePreviewState extends State<LyricsStylePreview>
    with SingleTickerProviderStateMixin {
  late final LyricsContent _content = LyricsStylePreview.sample(widget.style);
  late final LyricsScene _scene = lyricsSceneOf(_content, 0);
  final _frame = ValueNotifier<LyricsFrame?>(null);
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final songUs = elapsed.inMicroseconds % LyricsStylePreview.loopUs;
      final frame = _scene.frameAt(songUs);
      if (frame != _frame.value) _frame.value = frame;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF111111),
    child: CustomPaint(
      painter: _PreviewPainter(_content, _frame),
      size: Size.infinite,
    ),
  );
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.content, this.frame) : super(repaint: frame);

  final LyricsContent content;
  final ValueNotifier<LyricsFrame?> frame;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = frame.value;
    if (shown == null) return;
    final layout = LyricsLayout.of(content);
    const margin = 6.0;
    final box = layout.size;
    final fit = [
      (size.width - margin * 2) / box.width,
      (size.height - margin * 2) / box.height,
    ].reduce((a, b) => a < b ? a : b);
    final fontSize = LyricsLayout.referenceFontSize * fit;
    final drawn = box * fit;
    canvas.save();
    canvas.translate(
      (size.width - drawn.width) / 2,
      (size.height - drawn.height) / 2,
    );
    paintLyricsFrame(canvas, layout, shown, fontSize);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => old.content != content;
}
