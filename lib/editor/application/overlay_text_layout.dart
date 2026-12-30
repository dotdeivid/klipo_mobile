import 'dart:math' as math;

import 'package:flutter/widgets.dart' show StringCharacters;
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

  /// Most units [letterRects] splits a text in.
  static const maxLetterUnits = 48;

  /// The rectangles, as fractions of [size], that reveal the text unit by
  /// unit in reading order (a letter, or [maxLetterUnits] at most: longer
  /// texts reveal several letters at a time). Neighbours share their edges
  /// and the first, last, top and bottom ones reach the box's border, so
  /// revealing every unit shows the whole box, background included.
  late final List<Rect> letterRects = _letterRects();

  List<Rect> _letterRects() {
    const maxUnits = maxLetterUnits;
    final text = content.text;
    final letters = <(int, int)>[];
    var offset = 0;
    for (final letter in text.characters) {
      if (letter.trim().isNotEmpty) letters.add((offset, letter.length));
      offset += letter.length;
    }
    if (letters.isEmpty || size.isEmpty) return const [];
    final perUnit = (letters.length / maxUnits).ceil();
    final metrics = _painter.computeLineMetrics();
    // The text's own line of a box, by the line metrics, not by its top: the
    // glyph boxes of one line may have different tops.
    int lineOf(TextBox box) {
      final y = (box.top + box.bottom) / 2;
      var best = 0;
      var bestGap = double.infinity;
      for (var i = 0; i < metrics.length; i++) {
        final top = metrics[i].baseline - metrics[i].ascent;
        final bottom = metrics[i].baseline + metrics[i].descent;
        final gap = y < top ? top - y : (y > bottom ? y - bottom : 0.0);
        if (gap < bestGap) {
          best = i;
          bestGap = gap;
        }
      }
      return best;
    }

    // The units' rects by line; a unit that wraps is cut at the line break,
    // so every rect stays within one line.
    final lines = <int, List<Rect>>{};
    for (var i = 0; i < letters.length; i += perUnit) {
      final first = letters[i];
      final last = letters[math.min(i + perUnit, letters.length) - 1];
      final boxes = _painter.getBoxesForSelection(
        TextSelection(baseOffset: first.$1, extentOffset: last.$1 + last.$2),
      );
      final perLine = <int, Rect>{};
      for (final box in boxes) {
        final rect = box.toRect().shift(Offset(paddingX, paddingY));
        final line = lineOf(box);
        perLine[line] = perLine[line]?.expandToInclude(rect) ?? rect;
      }
      for (final MapEntry(key: line, value: rect) in perLine.entries) {
        lines.putIfAbsent(line, () => []).add(rect);
      }
    }
    if (lines.isEmpty) return const [];
    final order = lines.keys.toList()..sort();
    // Where each line starts: the middle of the gap to the line above, so
    // the lines tile the box from its top to its bottom.
    double top(int l) => lines[order[l]]!.map((r) => r.top).reduce(math.min);
    double bottom(int l) =>
        lines[order[l]]!.map((r) => r.bottom).reduce(math.max);
    final rects = <Rect>[];
    for (var l = 0; l < order.length; l++) {
      final line = lines[order[l]]!..sort((a, b) => a.left.compareTo(b.left));
      final from = l == 0 ? 0.0 : (bottom(l - 1) + top(l)) / 2;
      final to = l == order.length - 1
          ? size.height
          : (bottom(l) + top(l + 1)) / 2;
      for (var i = 0; i < line.length; i++) {
        // Each unit reaches into the gap up to its neighbour.
        final left = i == 0 ? 0.0 : line[i].left;
        final right = i == line.length - 1 ? size.width : line[i + 1].left;
        rects.add(
          Rect.fromLTRB(
            left / size.width,
            from / size.height,
            right / size.width,
            to / size.height,
          ),
        );
      }
    }
    return rects;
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
