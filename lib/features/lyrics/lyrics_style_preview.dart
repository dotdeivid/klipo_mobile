import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/cache/cache_providers.dart';
import '../../overlays/sprite_scene.dart';
import 'application/lyrics_caches.dart';
import 'application/lyrics_frame_painter.dart';
import 'application/lyrics_layout.dart';
import 'application/styles/lyrics_styles.dart';
import 'domain/lyrics_content.dart';
import 'domain/lyrics_style.dart';

/// A short sample of lyrics in [style], looping on a dark square: the same
/// scene and painter the editor uses, fitted to the space it gets.
class LyricsStylePreview extends ConsumerStatefulWidget {
  const LyricsStylePreview({
    required this.style,
    this.animate = true,
    super.key,
  });

  final LyricsStyle style;

  /// Plays the sample; when false it rests on a frame with text, so only
  /// the tiles that matter keep a ticker running.
  final bool animate;

  /// Where a resting preview stands: the second line shown.
  static const restUs = 3200000;

  /// Sample lyrics with word timing, so each style shows its finest reveal.
  /// Short lines, so the text fills the small tile.
  static const sampleLrc =
      '[00:00.60]<00:00.60>Tu <00:00.90>canción\n'
      '[00:02.50]<00:02.50>acá <00:03.00>suena\n';

  /// The part of [style]'s box the tile shows, as fractions: where the
  /// sample's text is, so it is drawn as large as fits (Typewriter's page
  /// is mostly empty rows; Teleprompter and Wheel have side margins).
  static Rect focusOf(LyricsStyle style) => switch (style) {
    LyricsStyle.block => const Rect.fromLTWH(0, 0, 1, 1),
    LyricsStyle.typewriter => const Rect.fromLTWH(0, 0, 7 / 16, 3.5 / 12),
    LyricsStyle.teleprompter ||
    LyricsStyle.wheel => const Rect.fromLTWH(0.12, 0, 0.76, 1),
  };
  static const loopUs = 4500000;

  /// Content in [style] with its usual font (see [LyricsContent.fontFor]).
  static LyricsContent sample(LyricsStyle style) => LyricsContent(
    lrc: sampleLrc,
    style: style,
    font: LyricsContent.fontFor(style),
  );

  @override
  ConsumerState<LyricsStylePreview> createState() => _LyricsStylePreviewState();
}

class _LyricsStylePreviewState extends ConsumerState<LyricsStylePreview>
    with SingleTickerProviderStateMixin {
  late final LyricsContent _content = LyricsStylePreview.sample(widget.style);
  late final LyricsCaches _caches = LyricsCaches.of(
    ref.read(cacheScopeProvider),
  );
  late final SpriteScene _scene = lyricsSceneOf(_caches, _content, 0);
  late final _frame = ValueNotifier<SpriteFrame?>(
    _scene.frameAt(LyricsStylePreview.restUs),
  );
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final songUs = elapsed.inMicroseconds % LyricsStylePreview.loopUs;
      final frame = _scene.frameAt(songUs);
      if (frame != _frame.value) _frame.value = frame;
    });
    if (widget.animate) _ticker.start();
  }

  @override
  void didUpdateWidget(LyricsStylePreview old) {
    super.didUpdateWidget(old);
    if (widget.animate == old.animate) return;
    if (widget.animate) {
      _ticker.start();
    } else {
      _ticker.stop();
      _frame.value = _scene.frameAt(LyricsStylePreview.restUs);
    }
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
      painter: _PreviewPainter(_content, _frame, _caches),
      size: Size.infinite,
    ),
  );
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.content, this.frame, this.caches)
    : super(repaint: frame);

  final LyricsContent content;
  final LyricsCaches caches;
  final ValueNotifier<SpriteFrame?> frame;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = frame.value;
    if (shown == null) return;
    final layout = caches.layoutOf(content);
    const margin = 6.0;
    final box = layout.size;
    final focus = LyricsStylePreview.focusOf(content.style);
    final shownWidth = box.width * focus.width;
    final shownHeight = box.height * focus.height;
    final fit = [
      (size.width - margin * 2) / shownWidth,
      (size.height - margin * 2) / shownHeight,
    ].reduce((a, b) => a < b ? a : b);
    final fontSize = LyricsLayout.referenceFontSize * fit;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - shownWidth * fit) / 2 - box.width * focus.left * fit,
      (size.height - shownHeight * fit) / 2 - box.height * focus.top * fit,
    );
    paintLyricsFrame(canvas, layout, shown, fontSize);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      old.content != content || old.caches != caches;
}
