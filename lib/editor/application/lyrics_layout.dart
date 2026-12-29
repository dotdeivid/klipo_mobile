import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../domain/lyrics.dart';
import '../domain/overlay.dart';
import 'lyrics_frame.dart';

/// How the lines of a lyrics overlay are laid out and painted. Laid out
/// once at [referenceFontSize] and drawn scaled, so rows wrap the same in the
/// preview and in the PNGs the export renders. Each line is a block of
/// uppercase bold rows, left aligned and centered vertically in a box that
/// fits the tallest line, so the overlay keeps one size. Short rows are
/// drawn larger for emphasis (see [emphasisScale]).
class LyricsLayout {
  LyricsLayout._(this.content) {
    final width = LyricsContent.widthEms * referenceFontSize;
    _lines = [
      for (final line in content.lines) _LineLayout.of(content, line, width),
    ];
    _waiting = _LineLayout.rows(content, [waitingText], width, emphasis: false);
    final height = _lines.fold(
      _waiting.height,
      (h, l) => math.max(h, l.height),
    );
    size = Size(width, height);
  }

  static const referenceFontSize = 100.0;

  /// Shown before the first sung line of the fragment.
  static const waitingText = '•••';

  /// Size of an emphasized row (at most two words) over the others.
  static const emphasisScale = 1.4;

  final LyricsContent content;
  late final List<_LineLayout> _lines;
  late final _LineLayout _waiting;

  /// The box at [referenceFontSize].
  late final Size size;

  /// The box at [fontSize].
  Size sizeAt(double fontSize) => size * (fontSize / referenceFontSize);

  /// The rects (fractions of the box) each unit of line [lineIndex] shows
  /// through: every word, or the whole line, as [LyricsAnimation.reveals];
  /// [LyricsFrame.waitingIndex] for the waiting dots.
  List<List<Rect>> unitRects(int lineIndex) {
    final line = _line(lineIndex);
    final top = _top(line);
    return [
      for (final unit in line.units)
        [
          for (final rect in unit)
            Rect.fromLTRB(
              rect.left / size.width,
              (rect.top + top) / size.height,
              rect.right / size.width,
              (rect.bottom + top) / size.height,
            ),
        ],
    ];
  }

  /// Paints [frame] at [fontSize] with the box's top left at the origin.
  void paint(Canvas canvas, LyricsFrame frame, double fontSize) {
    final line = _line(frame.lineIndex);
    final top = _top(line);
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
      line.paint(canvas, Offset(0, top));
      if (opacity < 1) canvas.restore();
      canvas.restore();
    }
    canvas.restore();
  }

  /// Paints line [lineIndex] whole at [fontSize], in one pass, with the
  /// box's top left at the origin (the PNG the export reveals by units).
  void paintLine(Canvas canvas, int lineIndex, double fontSize) {
    final line = _line(lineIndex);
    canvas.save();
    canvas.scale(fontSize / referenceFontSize);
    line.paint(canvas, Offset(0, _top(line)));
    canvas.restore();
  }

  _LineLayout _line(int lineIndex) =>
      lineIndex == LyricsFrame.waitingIndex ? _waiting : _lines[lineIndex];

  double _top(_LineLayout line) => (size.height - line.height) / 2;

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
    for (final line in [..._lines, _waiting]) {
      line.dispose();
    }
  }
}

/// A row of a line: its painter and where it starts below the line's top.
typedef _Row = ({TextPainter painter, double top});

/// One laid out line: its rows and, per unit, the rects it covers (at the
/// reference size, relative to the line's top left). Rows are filled word
/// by word up to the width; a word never spans two rows.
class _LineLayout {
  _LineLayout._(this.rows, this.units, this.height);

  /// [line] revealed by word (each word a unit) or whole (one unit).
  factory _LineLayout.of(LyricsContent content, LyricLine line, double width) {
    final byWord = content.style.shownFor(line) == LyricsGranularity.word;
    final words = byWord
        ? [for (final w in line.words) w.text]
        : line.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final layout = _LineLayout.rows(content, words, width);
    if (byWord) return layout;
    // Revealed whole: one unit made of every word's rects.
    return _LineLayout._(layout.rows, [
      [for (final unit in layout.units) ...unit],
    ], layout.height);
  }

  /// [words] (each a unit) in rows up to [width]; short rows emphasized
  /// unless the line is a single row or [emphasis] is off.
  factory _LineLayout.rows(
    LyricsContent content,
    List<String> words,
    double width, {
    bool emphasis = true,
  }) {
    const base = LyricsLayout.referenceFontSize;
    final upper = [for (final w in words) w.toUpperCase()];
    final measure = _painter(content, '', base);
    double widthOf(Iterable<String> row) {
      measure.text = _span(content, row.join(' '), base);
      measure.layout();
      return measure.width;
    }

    // Greedy rows at the base size.
    final rowsOfWords = <List<int>>[];
    for (var i = 0; i < upper.length; i++) {
      final current = rowsOfWords.isEmpty ? null : rowsOfWords.last;
      if (current != null &&
          widthOf([
                for (final j in [...current, i]) upper[j],
              ]) <=
              width) {
        current.add(i);
      } else {
        rowsOfWords.add([i]);
      }
    }
    measure.dispose();

    final rows = <_Row>[];
    final units = List.generate(upper.length, (_) => <Rect>[]);
    var top = 0.0;
    for (final row in rowsOfWords) {
      final text = row.map((i) => upper[i]).join(' ');
      var size = base;
      if (emphasis && rowsOfWords.length > 1 && row.length <= 2) {
        final big = _painter(content, text, base * LyricsLayout.emphasisScale);
        if (big.width <= width) size = base * LyricsLayout.emphasisScale;
        big.dispose();
      }
      // A single word wider than the box wraps inside it.
      final painter = _painter(content, text, size, maxWidth: width);
      // Grown a little so glyphs that overhang their advance are not
      // clipped; less than half a space, so a word never shows its neighbour.
      final growX = size * 0.1;
      final growY = size * 0.05;
      var start = 0;
      for (final i in row) {
        final end = start + upper[i].length;
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        )) {
          units[i].add(
            Rect.fromLTRB(
              box.left - growX,
              box.top + top - growY,
              box.right + growX,
              box.bottom + top + growY,
            ),
          );
        }
        start = end + 1;
      }
      rows.add((painter: painter, top: top));
      top += painter.height;
    }
    return _LineLayout._(rows, units, math.max(top, base));
  }

  final List<_Row> rows;
  final List<List<Rect>> units;
  final double height;

  void paint(Canvas canvas, Offset origin) {
    for (final row in rows) {
      row.painter.paint(canvas, origin + Offset(0, row.top));
    }
  }

  void dispose() {
    for (final row in rows) {
      row.painter.dispose();
    }
  }

  static TextPainter _painter(
    LyricsContent content,
    String text,
    double fontSize, {
    double maxWidth = double.infinity,
  }) => TextPainter(
    text: _span(content, text, fontSize),
    textAlign: TextAlign.left,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);

  static TextSpan _span(LyricsContent content, String text, double fontSize) =>
      TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontFamily: content.font.family,
          fontWeight: FontWeight.bold,
          color: Color(content.color),
          height: 1.1,
        ),
      );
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
