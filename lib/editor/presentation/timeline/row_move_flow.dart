import 'package:material_ui/material_ui.dart';

import '../../domain/project.dart';
import 'timeline_layout.dart';
import 'timeline_row_move_gesture.dart';

/// The piece grabbed by a row move: its id, length and timeline start.
typedef RowPiece = ({String id, int durationUs, int startUs});

/// One kind of row move (audio or overlay): the gesture state plus what
/// differs between kinds. The flow itself is shared by
/// [RowPieceMoveController].
class RowMoveFlow {
  RowMoveFlow({
    required this.locate,
    required this.rowEdges,
    required this.place,
    required this.commit,
    this.minStartUs = _fromZero,
  });

  static int _fromZero(int durationUs) => 0;

  final RowMoveGesture gesture = RowMoveGesture();

  /// The piece under the finger ([x] is the timeline x of [local]).
  final RowPiece? Function(
    TimelineLayout layout,
    Offset local,
    double x,
    int fingerUs,
  )
  locate;

  /// Edges of the row's other pieces, worth snapping to besides the shared
  /// targets of [TimelineSnapping].
  final Iterable<int> Function(Project project, String id) rowEdges;

  /// Where the piece is drawn, where it lands for a snapped [startUs] and
  /// how long it is once landed (an audio dropped before 0 is cut).
  final ({int startUs, int landingUs, int landingDurationUs}) Function(
    Project project,
    String id,
    int startUs,
  )
  place;

  /// Applies the drop to the project.
  final void Function(String id, int startUs) commit;

  /// Earliest start of a piece of a given length: 0 unless the row lets
  /// pieces hang before the start.
  final int Function(int durationUs) minStartUs;
}
