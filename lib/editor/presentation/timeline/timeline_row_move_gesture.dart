import 'dart:math' as math;

/// State and math of a long-press move of a piece (an audio or an overlay)
/// along its row: the piece follows the finger and would land at [landingUs]
/// if dropped now.
class RowMoveGesture {
  /// Id of the piece held; null when no move is running.
  String? pieceId;
  int durationUs = 0;

  /// How far into the piece the finger grabbed it.
  int grabUs = 0;
  double fingerX = 0;

  /// Where the piece is drawn, following the finger (snapped).
  int startUs = 0;

  /// Where the piece ends up on drop, once neighbours are pushed aside.
  int landingUs = 0;

  bool get active => pieceId != null;

  void begin({
    required String id,
    required int durationUs,
    required int pieceStartUs,
    required int fingerUs,
    required double fingerX,
  }) {
    pieceId = id;
    this.durationUs = durationUs;
    grabUs = fingerUs - pieceStartUs;
    this.fingerX = fingerX;
    startUs = pieceStartUs;
    landingUs = pieceStartUs;
  }

  /// Timeline start of a piece of [durationUs] held at [grabUs] with the
  /// finger at [fingerUs]: never before 0, and its start or end snapped to a
  /// point of [snapPointsUs] closer than [radiusUs] (the nearest wins).
  static int startAt({
    required int fingerUs,
    required int grabUs,
    required int durationUs,
    required List<int> snapPointsUs,
    required int radiusUs,
  }) {
    final free = math.max(0, fingerUs - grabUs);
    var best = free;
    var bestDistance = radiusUs + 1;
    for (final point in snapPointsUs) {
      for (final candidate in [point, point - durationUs]) {
        final distance = (candidate - free).abs();
        if (candidate >= 0 && distance < bestDistance) {
          best = candidate;
          bestDistance = distance;
        }
      }
    }
    return best;
  }
}
