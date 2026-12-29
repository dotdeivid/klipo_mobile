import 'package:flutter/rendering.dart';

/// A row of a piece: its painter and its top left in the piece.
typedef PieceRow = ({TextPainter painter, Offset offset});

/// One laid out piece: its rows, its units (rects at the reference size, in
/// piece coordinates) and, for letters, the caret after each one. With a
/// [background], each unit is drawn over a box of it, so a box shows with
/// its word.
class LaidOutPiece {
  LaidOutPiece(
    this.rows,
    this.units,
    this.wordStarts,
    this.size,
    this.carets, {
    Color? background,
  }) : _fill = null,
       _color = background;

  /// A filled rect of [cell] in [color] (the typewriter cursor).
  LaidOutPiece.fill(Size cell, Color color)
    : rows = const [],
      units = const [],
      wordStarts = const [0],
      size = cell,
      carets = const [],
      _fill = Offset.zero & cell,
      _color = color;

  final List<PieceRow> rows;
  final List<List<Rect>> units;
  final List<int> wordStarts;
  final Size size;
  final List<Offset> carets;
  final Rect? _fill;
  final Color? _color;

  Offset get start => rows.isEmpty ? Offset.zero : rows.first.offset;

  void paint(Canvas canvas) {
    final fill = _fill;
    if (fill != null) {
      canvas.drawRect(fill, Paint()..color = _color!);
      return;
    }
    if (_color case final background?) {
      // One path, so the boxes of touching units do not overlap their alpha.
      final boxes = Path();
      for (final unit in units) {
        unit.forEach(boxes.addRect);
      }
      canvas.drawPath(boxes, Paint()..color = background);
    }
    for (final row in rows) {
      row.painter.paint(canvas, row.offset);
    }
  }

  void dispose() {
    for (final row in rows) {
      row.painter.dispose();
    }
  }
}
