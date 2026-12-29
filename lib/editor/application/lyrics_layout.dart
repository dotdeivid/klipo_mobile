import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../domain/lyrics.dart';
import '../domain/overlay.dart';
import 'lyrics_frame.dart';

/// How the lines of a lyrics overlay are laid out and painted. Laid out
/// once at [referenceFontSize] and drawn scaled, so rows wrap the same in the
/// preview and in the PNGs the export renders. Each line is a block of
/// uppercase bold rows, left aligned and centered vertically in a box that
/// fits the tallest line, so the overlay keeps one size.
class LyricsLayout {
  LyricsLayout._(this.content) {
    final width = LyricsContent.widthEms * referenceFontSize;
    _lines = [
      for (final line in content.lines) _LineLayout(content, line, width),
    ];
    final height = _lines.fold(
      referenceFontSize,
      (h, l) => math.max(h, l.height),
    );
    size = Size(width, height);
  }

  static const referenceFontSize = 100.0;

  final LyricsContent content;
  late final List<_LineLayout> _lines;

  /// The box at [referenceFontSize].
  late final Size size;

  /// The box at [fontSize].
  Size sizeAt(double fontSize) => size * (fontSize / referenceFontSize);

  /// The rects (fractions of the box) each unit of line [lineIndex] shows
  /// through: every word, or the whole line, as [LyricsAnimation.reveals].
  List<List<Rect>> unitRects(int lineIndex) => [
    for (final unit in _lines[lineIndex].units)
      [
        for (final rect in unit)
          Rect.fromLTRB(
            rect.left / size.width,
            (rect.top + _top(lineIndex)) / size.height,
            rect.right / size.width,
            (rect.bottom + _top(lineIndex)) / size.height,
          ),
      ],
  ];

  /// Paints [frame] at [fontSize] with the box's top left at the origin.
  void paint(Canvas canvas, LyricsFrame frame, double fontSize) {
    final line = _lines[frame.lineIndex];
    final top = _top(frame.lineIndex);
    canvas.save();
    canvas.scale(fontSize / referenceFontSize);
    for (var i = 0; i < line.units.length && i < frame.opacities.length; i++) {
      final opacity = frame.opacities[i];
      if (opacity <= 0) continue;
      final clip = Path();
      for (final rect in line.units[i]) {
        clip.addRect(rect.shift(Offset(0, top)));
      }
      canvas.save();
      canvas.clipPath(clip);
      if (opacity < 1) {
        canvas.saveLayer(
          clip.getBounds(),
          Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
        );
      }
      line.painter.paint(canvas, Offset(0, top));
      if (opacity < 1) canvas.restore();
      canvas.restore();
    }
    canvas.restore();
  }

  /// Paints line [lineIndex] whole at [fontSize], in one pass, with the
  /// box's top left at the origin (the PNG the export reveals by units).
  void paintLine(Canvas canvas, int lineIndex, double fontSize) {
    canvas.save();
    canvas.scale(fontSize / referenceFontSize);
    _lines[lineIndex].painter.paint(canvas, Offset(0, _top(lineIndex)));
    canvas.restore();
  }

  double _top(int lineIndex) => (size.height - _lines[lineIndex].height) / 2;

  static const _cacheLimit = 4;
  static final _cache = <Object, LyricsLayout>{};

  /// A shared layout of [content]; owned by the cache. Keyed by what changes
  /// the drawing only, so moving or trimming the overlay (its song offset)
  /// reuses it.
  static LyricsLayout of(LyricsContent content) {
    final key = (content.lrc, content.style, content.font, content.color);
    final hit = _cache.remove(key);
    final layout = hit ?? LyricsLayout._(content);
    _cache[key] = layout;
    if (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first)!._dispose();
    }
    return layout;
  }

  void _dispose() {
    for (final line in _lines) {
      line.painter.dispose();
    }
  }
}

/// One laid out line: its painter and, per unit, the rects it covers (at
/// the reference size, relative to the line's top left).
class _LineLayout {
  factory _LineLayout(LyricsContent content, LyricLine line, double width) {
    final byWord = content.style.shownFor(line) == LyricsGranularity.word;
    final words = byWord ? [for (final w in line.words) w.text] : [line.text];
    final ranges = <TextRange>[];
    final text = StringBuffer();
    for (final word in words) {
      if (text.isNotEmpty) text.write(' ');
      final upper = word.toUpperCase();
      ranges.add(
        TextRange(start: text.length, end: text.length + upper.length),
      );
      text.write(upper);
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text.toString(),
        style: TextStyle(
          fontSize: LyricsLayout.referenceFontSize,
          fontFamily: content.font.family,
          fontWeight: FontWeight.bold,
          color: Color(content.color),
          height: 1.1,
        ),
      ),
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);
    // Grown a little so glyphs that overhang their advance are not clipped;
    // less than half a space, so a word never shows its neighbour.
    const growX = LyricsLayout.referenceFontSize * 0.1;
    const growY = LyricsLayout.referenceFontSize * 0.05;
    final units = [
      for (final range in ranges)
        [
          for (final box in painter.getBoxesForSelection(
            TextSelection(baseOffset: range.start, extentOffset: range.end),
          ))
            Rect.fromLTRB(
              box.left - growX,
              box.top - growY,
              box.right + growX,
              box.bottom + growY,
            ),
        ],
    ];
    return _LineLayout._(painter, units);
  }

  _LineLayout._(this.painter, this.units);

  final TextPainter painter;
  final List<List<Rect>> units;

  double get height => painter.height;
}

/// Paints [frame] of a lyrics overlay at [fontSize] into its box; repaints
/// only when what is shown changes.
class LyricsOverlayPainter extends CustomPainter {
  const LyricsOverlayPainter(this.content, this.frame, this.fontSize);

  final LyricsContent content;
  final LyricsFrame? frame;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = frame;
    if (shown == null) return;
    LyricsLayout.of(content).paint(canvas, shown, fontSize);
  }

  @override
  bool shouldRepaint(LyricsOverlayPainter old) =>
      old.frame != frame || old.content != content || old.fontSize != fontSize;
}
