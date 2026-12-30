import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../../../editor/application/overlay_text_layout.dart';
import '../domain/lyric_line.dart';
import '../domain/lyrics_content.dart';
import '../domain/lyrics_style.dart';
import 'lyrics_laid_out_piece.dart';
import 'lyrics_look.dart';
import 'lyrics_piece.dart';

/// The pieces a lyrics overlay draws (see [LyricsPiece]), laid out once at
/// [referenceFontSize] and drawn scaled, so rows wrap the same in the
/// preview and in the PNGs the export renders. Each LRC line is a block of
/// rows as wide as the box, filled word by word (Block mixes sizes, see
/// [blockSizes]); each style decides the
/// case, alignment and font (see [LyricsLook]) and where the pieces go (see the
/// scenes in lyrics_styles/). The box keeps one size for the whole song.
class LyricsLayout {
  /// [widthEms] overrides the style's box width (in ems), for a preview
  /// box of another shape; the overlay always uses the style's.
  LyricsLayout(this.content, {double? widthEms})
    : _look = LyricsLook.of(content.style) {
    width = (widthEms ?? _look.widthEms) * referenceFontSize;
    _lines = [
      for (final (i, line) in content.lines.indexed)
        _piece(_wordsOf(line), wholeLine: line, index: i),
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

  /// The sizes a Block run of words takes, over the reference size; the
  /// largest only for a single word.
  static const blockSizes = [1.0, 1.5, 2.0, 2.5, 4.0];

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
  /// waiting dots are one unit. Line [index] seeds Block's run sizes.
  LaidOutPiece _piece(List<String> words, {LyricLine? wholeLine, int? index}) {
    const base = referenceFontSize;
    final cased = [for (final w in words) _cased(w)];
    final measure = _painter('', base);
    double widthOf(Iterable<int> row, double size) {
      measure.text = _span(row.map((i) => cased[i]).join(' '), size);
      measure.layout();
      return measure.width;
    }

    // Each run of words takes one size and wraps up to the width at it.
    final rowsOfWords = <({List<int> words, double size})>[];
    void wrap(Iterable<int> run, double size) {
      List<int>? current;
      for (final i in run) {
        if (current != null && widthOf([...current, i], size) <= width) {
          current.add(i);
        } else {
          current = [i];
          rowsOfWords.add((words: current, size: size));
        }
      }
    }

    if (_look.mixedSizes && wholeLine != null && cased.isNotEmpty) {
      for (final (run, scale) in _blockRuns(
        cased,
        _seed(index ?? 0, wholeLine.text),
        (run, scale) => widthOf(run, base * scale) <= width,
      )) {
        wrap(run, base * scale);
      }
    } else {
      wrap(Iterable.generate(cased.length), base);
    }
    measure.dispose();

    final rows = <PieceRow>[];
    final wordRects = List.generate(cased.length, (_) => <Rect>[]);
    final charRects = <List<Rect>>[];
    final charWord = <int>[];
    final carets = <Offset>[];
    // A single word wider than the box wraps inside it.
    final painters = [
      for (final (:words, :size) in rowsOfWords)
        _painter(words.map((i) => cased[i]).join(' '), size, maxWidth: width),
    ];
    final bands = _look.mixedSizes ? _tightBands(rowsOfWords, painters) : null;
    var top = 0.0;
    var bottom = 0.0;
    for (final (r, (words: row, :size)) in rowsOfWords.indexed) {
      final painter = painters[r];
      final band = bands?[r];
      top = band?.y ?? top;
      final left = _look.center ? (width - painter.width) / 2 : 0.0;
      // Grown a little so glyphs that overhang their advance are not
      // clipped; less than half a space (a hair for letters), so a unit
      // never shows its neighbour. Tight rows clip to their band instead,
      // so a word never shows a piece of the row below.
      final growX = size * (_look.byChar ? 0.02 : 0.1);
      final growY = size * 0.05;
      Rect grown(TextBox b) => Rect.fromLTRB(
        left + b.left - growX,
        band?.top ?? top + b.top - growY,
        left + b.right + growX,
        band?.bottom ?? top + b.bottom + growY,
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
      bottom = band?.bottom ?? top + painter.height;
      top += painter.height;
    }
    final size = Size(width, math.max(bottom, base));

    if (_look.byChar) {
      final wordStarts = <int>[];
      var c = 0;
      for (var w = 0; w <= cased.length; w++) {
        while (c < charWord.length && charWord[c] < w) {
          c++;
        }
        wordStarts.add(c);
      }
      return LaidOutPiece(
        rows,
        charRects,
        wordStarts,
        size,
        carets,
        background: _background,
      );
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
        background: _background,
      );
    }
    return LaidOutPiece(
      rows,
      wordRects,
      [for (var i = 0; i <= cased.length; i++) i],
      size,
      const [],
      background: _background,
    );
  }

  /// Where Block's rows go: one after another with a short, steady gap
  /// between one's baseline and the next one's capitals, as in the
  /// reference, whatever their sizes; wider only where a comma below meets
  /// an accent above. For each row, the top of its painter and the band its
  /// glyphs take (accents and descenders included), which do not overlap.
  static List<({double y, double top, double bottom})> _tightBands(
    List<({List<int> words, double size})> rows,
    List<TextPainter> painters,
  ) {
    const base = referenceFontSize;
    final bands = <({double y, double top, double bottom})>[];
    var lastBaseline = 0.0;
    var lastDescent = 0.0;
    for (final (r, painter) in painters.indexed) {
      final size = rows[r].size;
      final text = painter.plainText;
      final metrics = painter.computeLineMetrics();
      final cap = size * _capHeight;
      final ascent = text.runes.any((c) => c > 0x7f) ? size * _mark : 0.0;
      final descent = _descenders.hasMatch(text) ? size * _mark : 0.0;
      final hair = size * 0.03;
      // The first row leaves room above its capitals for its accents, so
      // they are not cut by the top of the box (or of its exported piece).
      final capTop = r == 0
          ? math.max(metrics.first.baseline - cap, ascent + hair)
          : lastBaseline +
                math.max(base * _rowGap, lastDescent + ascent + 2 * hair);
      final y = capTop - (metrics.first.baseline - cap);
      lastBaseline = y + metrics.last.baseline;
      lastDescent = descent;
      bands.add((
        y: y,
        top: capTop - ascent - hair,
        bottom: lastBaseline + descent + hair,
      ));
    }
    return bands;
  }

  /// Capital height over the font size (about that of the bundled fonts).
  static const _capHeight = 0.72;

  /// Room an accent above or a comma below takes, over the font size.
  static const _mark = 0.26;

  /// Gap from a row's baseline to the next one's capitals, over the
  /// reference size.
  static const _rowGap = 0.3;

  static final _descenders = RegExp(r'[,;()\[\]{}|/_QJgjpqy]');

  /// Block's runs of [words]: one to four words in a row, each run a size
  /// of [blockSizes] other than the previous run's, so every size change
  /// starts a row; a line of more than one word has two runs at least. A
  /// run takes only a size it [fits] in one row at, and is cut shorter
  /// when none of those differs from the previous run's (a lone word wider
  /// than the box at the smallest size wraps). Longer runs stay smaller.
  /// Drawn from [seed], so a line is laid out the same every time.
  static List<(List<int>, double)> _blockRuns(
    List<String> words,
    int seed,
    bool Function(List<int> run, double scale) fits,
  ) {
    final random = math.Random(seed);
    final runs = <(List<int>, double)>[];
    double? previous;
    var i = 0;
    while (i < words.length) {
      final left = words.length - i;
      final most = math.min(4, i == 0 && left > 1 ? left - 1 : left);
      var length = 1 + random.nextInt(most);
      List<double> pool;
      while (true) {
        final run = [for (var w = i; w < i + length; w++) w];
        // One word may take any size, two up to 2.5x, more up to 2x.
        final largest = switch (length) {
          1 => blockSizes.length,
          2 => blockSizes.length - 1,
          _ => blockSizes.length - 2,
        };
        pool = [
          for (final scale in blockSizes.take(largest))
            if (scale != previous && fits(run, scale)) scale,
        ];
        if (pool.isNotEmpty || length == 1) break;
        length--;
      }
      if (pool.isEmpty) pool = [blockSizes.first];
      final scale = pool[random.nextInt(pool.length)];
      runs.add(([for (var w = i; w < i + length; w++) w], scale));
      previous = scale;
      i += length;
    }
    return runs;
  }

  /// A seed from [index] and [text] that is the same on every run of the
  /// app (FNV-1a; String.hashCode is not guaranteed to be).
  static int _seed(int index, String text) {
    var hash = 0x811c9dc5 ^ index;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash;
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
    style: overlayWeightStyle(content.weight).copyWith(
      fontSize: fontSize,
      fontFamily: content.font.family,
      fontStyle: _look.italic ? FontStyle.italic : FontStyle.normal,
      color: Color(content.color),
      height: 1.1,
    ),
  );

  Color? get _background => switch (content.background) {
    final argb? => Color(argb),
    null => null,
  };

  /// Releases the text painters; the layout is unusable after it.
  void dispose() {
    for (final piece in [..._lines, _waiting]) {
      piece.dispose();
    }
  }
}
