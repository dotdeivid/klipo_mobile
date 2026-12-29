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

  /// How long the piece is once landed.
  int landingDurationUs = 0;

  /// The point the piece is snapped to now; null when it moves freely.
  int? snappedToUs;

  bool get active => pieceId != null;

  /// Records the point the piece is snapped to now and tells whether it has
  /// just locked onto it (it was free or on another point): the moment to
  /// give feedback, once per lock.
  bool lockOnto(int? pointUs) {
    final locked = pointUs != null && pointUs != snappedToUs;
    snappedToUs = pointUs;
    return locked;
  }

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
    landingDurationUs = durationUs;
    snappedToUs = null;
  }

  /// Timeline start of a piece of [durationUs] held at [grabUs] with the
  /// finger at [fingerUs]: never before [minStartUs], and its start or end
  /// snapped to a point of [snapPointsUs] closer than [radiusUs] (the nearest
  /// wins).
  /// [snappedToUs] is that point, or null when the piece moves freely.
  static ({int startUs, int? snappedToUs}) startAt({
    required int fingerUs,
    required int grabUs,
    required int durationUs,
    required List<int> snapPointsUs,
    required int radiusUs,
    int minStartUs = 0,
  }) {
    final free = math.max(minStartUs, fingerUs - grabUs);
    var best = free;
    int? snappedTo;
    var bestDistance = radiusUs + 1;
    for (final point in snapPointsUs) {
      for (final candidate in [point, point - durationUs]) {
        final distance = (candidate - free).abs();
        if (candidate >= minStartUs && distance < bestDistance) {
          best = candidate;
          snappedTo = point;
          bestDistance = distance;
        }
      }
    }
    return (startUs: best, snappedToUs: snappedTo);
  }
}
