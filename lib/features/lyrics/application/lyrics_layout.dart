import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../domain/lyric_line.dart';
import '../domain/lyrics_content.dart';
import '../domain/lyrics_style.dart';
import 'lyrics_laid_out_piece.dart';
import 'lyrics_look.dart';
import 'lyrics_piece.dart';

/// The pieces a lyrics overlay draws (see [LyricsPiece]), laid out once at
/// [referenceFontSize] and drawn scaled, so rows wrap the same in the
/// preview and in the PNGs the export renders. Each LRC line is a block of
/// rows as wide as the box, filled word by word; each style decides the
/// case, alignment and font (see [LyricsLook]) and where the pieces go (see the
/// scenes in lyrics_styles/). The box keeps one size for the whole song.
class LyricsLayout {
  LyricsLayout(this.content) : _look = LyricsLook.of(content.style) {
    width = _look.widthEms * referenceFontSize;
    _lines = [
      for (final line in content.lines) _piece(_wordsOf(line), wholeLine: line),
    ];
    _waiting = _piece([_look.waiting]);
    final measure = _painter('M', referenceFontSize);
    rowHeight = measure.height;
    _cursor = LaidOutPiece.fill(
      Size(measure.width * 0.6, rowHeight),
      Color(content.color),
    );
    measure.dispose();
    lineHeight = _lines.fold(
      _waiting.size.height,
      (h, l) => math.max(h, l.size.height),
    );
  }

  static const referenceFontSize = 100.0;

  /// Size of an emphasized row over the others.
  static const emphasisScale = 1.4;

  /// Rows a typewriter page holds.
  static const typewriterRows = 12;

  final LyricsContent content;
  final LyricsLook _look;
  late final List<LaidOutPiece> _lines;
  late final LaidOutPiece _waiting;
  late final LaidOutPiece _cursor;

  /// Width of the box and of every line piece, at the reference size.
  late final double width;

  /// Height of one row at the reference size.
  late final double rowHeight;

  /// Height of the tallest line piece (the waiting dots included).
  late final double lineHeight;

  /// The box at the reference size; each style sizes it for what it shows
  /// at once.
  Size get size => Size(width, switch (content.style) {
    LyricsStyle.block => lineHeight,
    LyricsStyle.typewriter => rowHeight * typewriterRows,
    LyricsStyle.teleprompter => lineHeight * 2.9,
    LyricsStyle.wheel => lineHeight * 2.6,
  });

  /// The box at [fontSize].
  Size sizeAt(double fontSize) => size * (fontSize / referenceFontSize);

  /// The size of [piece] at the reference size.
  Size pieceSize(int piece) => _pieceOf(piece).size;

  /// The rects each unit of [piece] covers, as fractions of the piece: its
  /// words, or its letters for Typewriter; one rect list per unit.
  List<List<Rect>> unitRects(int piece) {
    final p = _pieceOf(piece);
    return [
      for (final unit in p.units)
        [
          for (final r in unit)
            Rect.fromLTRB(
              r.left / p.size.width,
              r.top / p.size.height,
              r.right / p.size.width,
              r.bottom / p.size.height,
            ),
        ],
    ];
  }

  /// Index of the first unit of each word of [piece], then the unit count.
  List<int> wordStarts(int piece) => _pieceOf(piece).wordStarts;

  /// Where the caret is after unit [unit] of [piece] (before any, when -1):
  /// the top left of the next letter's cell, at the reference size, in
  /// piece coordinates.
  Offset caretAfter(int piece, int unit) {
    final p = _pieceOf(piece);
    if (unit < 0 || p.carets.isEmpty) return p.start;
    return p.carets[unit];
  }

  /// Paints [piece] with its top left at the origin, at the reference size.
  void paintPiece(Canvas canvas, int piece) => _pieceOf(piece).paint(canvas);

  LaidOutPiece _pieceOf(int piece) => switch (piece) {
    LyricsPiece.waiting => _waiting,
    LyricsPiece.cursor => _cursor,
    _ => _lines[piece],
  };

  List<String> _wordsOf(LyricLine line) =>
      content.style.shownFor(line) == LyricsGranularity.word
      ? [for (final w in line.words) w.text]
      : line.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// [words] in rows up to the width; one unit per word, or per letter for
  /// Typewriter. A line revealed whole (see [LyricsStyle.shownFor]) and the
  /// waiting dots are one unit.
  LaidOutPiece _piece(List<String> words, {LyricLine? wholeLine}) {
    const base = referenceFontSize;
    final cased = [for (final w in words) _cased(w)];
    final measure = _painter('', base);
    double widthOf(Iterable<int> row) {
      measure.text = _span(row.map((i) => cased[i]).join(' '), base);
      measure.layout();
      return measure.width;
    }

    final rowsOfWords = <List<int>>[];
    for (var i = 0; i < cased.length; i++) {
      final current = rowsOfWords.isEmpty ? null : rowsOfWords.last;
      if (current != null && widthOf([...current, i]) <= width) {
        current.add(i);
      } else {
        rowsOfWords.add([i]);
      }
    }
    measure.dispose();

    final rows = <PieceRow>[];
    final wordRects = List.generate(cased.length, (_) => <Rect>[]);
    final charRects = <List<Rect>>[];
    final charWord = <int>[];
    final carets = <Offset>[];
    var top = 0.0;
    for (final row in rowsOfWords) {
      final text = row.map((i) => cased[i]).join(' ');
      var size = base;
      if (_look.emphasis && rowsOfWords.length > 1 && row.length <= 2) {
        final big = _painter(text, base * emphasisScale);
        if (big.width <= width) size = base * emphasisScale;
        big.dispose();
      }
      // A single word wider than the box wraps inside it.
      final painter = _painter(text, size, maxWidth: width);
      final left = _look.center ? (width - painter.width) / 2 : 0.0;
      // Grown a little so glyphs that overhang their advance are not
      // clipped; less than half a space (a hair for letters), so a unit
      // never shows its neighbour.
      final growX = size * (_look.byChar ? 0.02 : 0.1);
      final growY = size * 0.05;
      Rect grown(TextBox b) => Rect.fromLTRB(
        left + b.left - growX,
        top + b.top - growY,
        left + b.right + growX,
        top + b.bottom + growY,
      );
      var start = 0;
      for (final i in row) {
        final end = start + cased[i].length;
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        )) {
          wordRects[i].add(grown(box));
        }
        if (_look.byChar) {
          for (var c = start; c < end; c++) {
            final boxes = painter.getBoxesForSelection(
              TextSelection(baseOffset: c, extentOffset: c + 1),
            );
            if (boxes.isEmpty) continue;
            charRects.add([for (final b in boxes) grown(b)]);
            charWord.add(i);
            carets.add(Offset(left + boxes.last.right, top + boxes.last.top));
          }
        }
        start = end + 1;
      }
      rows.add((painter: painter, offset: Offset(left, top)));
      top += painter.height;
    }
    final size = Size(width, math.max(top, base));

    if (_look.byChar) {
      final wordStarts = <int>[];
      var c = 0;
      for (var w = 0; w <= cased.length; w++) {
        while (c < charWord.length && charWord[c] < w) {
          c++;
        }
        wordStarts.add(c);
      }
      return LaidOutPiece(rows, charRects, wordStarts, size, carets);
    }
    final byWord =
        wholeLine != null &&
        content.style.shownFor(wholeLine) == LyricsGranularity.word;
    if (!byWord) {
      return LaidOutPiece(
        rows,
        [
          [for (final unit in wordRects) ...unit],
        ],
        const [0, 1],
        size,
        const [],
      );
    }
    return LaidOutPiece(
      rows,
      wordRects,
      [for (var i = 0; i <= cased.length; i++) i],
      size,
      const [],
    );
  }

  String _cased(String word) => switch (_look.textCase) {
    LyricsCase.upper => word.toUpperCase(),
    LyricsCase.lower => word.toLowerCase(),
    LyricsCase.asIs => word,
  };

  TextPainter _painter(
    String text,
    double fontSize, {
    double maxWidth = double.infinity,
  }) => TextPainter(
    text: _span(text, fontSize),
    textAlign: TextAlign.left,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxWidth);

  TextSpan _span(String text, double fontSize) => TextSpan(
    text: text,
    style: TextStyle(
      fontSize: fontSize,
      fontFamily: content.font.family,
      fontWeight: FontWeight.bold,
      fontStyle: _look.italic ? FontStyle.italic : FontStyle.normal,
      color: Color(content.color),
      height: 1.1,
    ),
  );

  /// Releases the text painters; the layout is unusable after it.
  void dispose() {
    for (final piece in [..._lines, _waiting]) {
      piece.dispose();
    }
  }
}
