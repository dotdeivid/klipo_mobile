import 'package:flutter/rendering.dart';

import '../../core/cache/cache_scope.dart';
import '../../core/cache/lru_cache.dart';
import '../domain/overlay.dart';

/// Longest side, in pixels, a rendered text PNG may have: larger bitmaps can
/// exceed the GPU's texture size in the export.
const maxOverlayPngSide = 4096;

/// Factor (at most 1) that brings a box of [size] within [maxSide] on its
/// longest side.
double overlayPngScale(Size size, {int maxSide = maxOverlayPngSide}) {
  final longest = size.width > size.height ? size.width : size.height;
  return longest > maxSide ? maxSide / longest : 1;
}

/// The [TextStyle] parts that draw [weight]: the weight a static font picks
/// its file by, and the axis a variable one (Oswald, Orbitron) reads.
TextStyle overlayWeightStyle(OverlayWeight weight) => TextStyle(
  fontWeight: FontWeight.values.firstWhere((w) => w.value == weight.value),
  fontVariations: [FontVariation.weight(weight.value.toDouble())],
);

/// How a text overlay is laid out and painted. The preview and the PNG the
/// export renders both use it, so they match: every measure is a multiple of
/// [fontSize], which makes the result independent of the resolution it is
/// drawn at (the PNG at a 1080 px short side, the preview at screen size).
class OverlayTextLayout {
  OverlayTextLayout(this.content, {required this.fontSize}) {
    final hasBackground = content.background != null;
    paddingX = fontSize * (hasBackground ? 0.4 : 0.1);
    paddingY = fontSize * (hasBackground ? 0.2 : 0.05);
    cornerRadius = fontSize * 0.25;
    _painter = TextPainter(
      text: TextSpan(
        text: content.text,
        style: overlayWeightStyle(content.weight).copyWith(
          fontSize: fontSize,
          fontFamily: content.font.family,
          color: Color(content.color),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    size = Size(_painter.width + 2 * paddingX, _painter.height + 2 * paddingY);
  }

  final TextContent content;
  final double fontSize;
  late final double paddingX;
  late final double paddingY;
  late final double cornerRadius;
  late final TextPainter _painter;

  /// Box of the text with its padding (the PNG is this, rounded up).
  late final Size size;

  /// Draws the text, over its background box when there is one, with the
  /// box's top left at the canvas origin.
  void paint(Canvas canvas) {
    final background = content.background;
    if (background != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(cornerRadius),
        ),
        Paint()..color = Color(background),
      );
    }
    _painter.paint(canvas, Offset(paddingX, paddingY));
  }

  void dispose() => _painter.dispose();
}

/// The text layouts of a session, shared: measuring a box and painting it in
/// the same frame lay the text out once. They are disposed when evicted or
/// cleared, so nobody keeps one past the call that got it.
class OverlayTextLayouts implements ScopedCache {
  static const _limit = 24;

  /// The text layouts of [scope].
  static OverlayTextLayouts of(CacheScope scope) =>
      scope.of(OverlayTextLayouts.new);

  final _cache = LruCache<(TextContent, double), OverlayTextLayout>(
    _limit,
    onEvict: (layout) => layout.dispose(),
  );

  int get length => _cache.length;

  /// The shared layout of [content] at [fontSize]. Owned by the cache;
  /// callers must not dispose it.
  OverlayTextLayout layout(TextContent content, double fontSize) =>
      _cache.obtain((
        content,
        fontSize,
      ), () => OverlayTextLayout(content, fontSize: fontSize));

  /// Size of the box of [content] at [fontSize].
  Size measure(TextContent content, double fontSize) =>
      layout(content, fontSize).size;

  @override
  void clear() => _cache.clear();
}

/// Paints a text overlay at [fontSize] into its box.
class OverlayTextPainter extends CustomPainter {
  const OverlayTextPainter(this.content, this.fontSize, this.layouts);

  final TextContent content;
  final double fontSize;
  final OverlayTextLayouts layouts;

  @override
  void paint(Canvas canvas, Size size) {
    layouts.layout(content, fontSize).paint(canvas);
  }

  @override
  bool shouldRepaint(OverlayTextPainter old) =>
      old.content != content ||
      old.fontSize != fontSize ||
      old.layouts != layouts;
}
