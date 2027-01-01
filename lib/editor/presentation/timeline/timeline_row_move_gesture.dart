import '../../domain/media_time.dart';

/// State and math of a long-press move of a piece (an audio or an overlay)
/// along its row: the piece follows the finger and would land at [landingUs]
/// if dropped now.
class RowMoveGesture {
  /// Id of the piece held; null when no move is running.
  String? pieceId;
  TimelineUs durationUs = TimelineUs.zero;

  /// How far into the piece the finger grabbed it.
  TimelineUs grabUs = TimelineUs.zero;
  double fingerX = 0;

  /// Where the piece is drawn, following the finger (snapped).
  TimelineUs startUs = TimelineUs.zero;

  /// Where the piece ends up on drop, once neighbours are pushed aside.
  TimelineUs landingUs = TimelineUs.zero;

  /// How long the piece is once landed.
  TimelineUs landingDurationUs = TimelineUs.zero;

  /// The point the piece is snapped to now; null when it moves freely.
  TimelineUs? snappedToUs;

  /// Where the piece started, and the pieces that move with it at their
  /// starts then (see [followerStartUs]).
  TimelineUs fromUs = TimelineUs.zero;
  Map<String, TimelineUs> partners = const {};

  /// False on the first frame, when the piece still has its own length, so
  /// it then shrinks into a square under the finger, like a reordered clip.
  bool settled = false;

  /// While it shrinks (just [settled]) its moves are animated; after that it
  /// follows the finger at once.
  bool shrinking = false;

  /// Whether the finger or the row has moved since the piece was held:
  /// released before that, the piece stays where it was.
  bool moved = false;

  /// Counts holds, so a late timer of an earlier hold leaves this one alone.
  int hold = 0;

  bool get active => pieceId != null;

  /// Where piece [id] is drawn while it moves with the held one: shifted as
  /// much as it is. Null when it does not move with it.
  TimelineUs? followerStartUs(String id) {
    if (!active) return null;
    final from = partners[id];
    return from == null ? null : from + (startUs - fromUs);
  }

  /// Records the point the piece is snapped to now and tells whether it has
  /// just locked onto it (it was free or on another point): the moment to
  /// give feedback, once per lock.
  bool lockOnto(TimelineUs? pointUs) {
    final locked = pointUs != null && pointUs != snappedToUs;
    snappedToUs = pointUs;
    return locked;
  }

  void begin({
    required String id,
    required TimelineUs durationUs,
    required TimelineUs pieceStartUs,
    required TimelineUs fingerUs,
    required double fingerX,
    Map<String, TimelineUs> partners = const {},
  }) {
    pieceId = id;
    fromUs = pieceStartUs;
    this.partners = partners;
    this.durationUs = durationUs;
    grabUs = fingerUs - pieceStartUs;
    this.fingerX = fingerX;
    startUs = pieceStartUs;
    landingUs = pieceStartUs;
    landingDurationUs = durationUs;
    snappedToUs = null;
    settled = false;
    shrinking = false;
    moved = false;
    hold++;
  }

  /// Timeline start of a piece of [durationUs] held at [grabUs] with the
  /// finger at [fingerUs]: never before [minStartUs], and its start or end
  /// snapped to a point of [snapPointsUs] closer than [radiusUs] (the nearest
  /// wins).
  /// [snappedToUs] is that point, or null when the piece moves freely.
  static ({TimelineUs startUs, TimelineUs? snappedToUs}) startAt({
    required TimelineUs fingerUs,
    required TimelineUs grabUs,
    required TimelineUs durationUs,
    required List<TimelineUs> snapPointsUs,
    required TimelineUs radiusUs,
    TimelineUs minStartUs = TimelineUs.zero,
  }) {
    final free = minStartUs.max(fingerUs - grabUs);
    var best = free;
    TimelineUs? snappedTo;
    var bestDistance = radiusUs + const TimelineUs(1);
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
