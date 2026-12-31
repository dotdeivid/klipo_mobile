import 'package:material_ui/material_ui.dart';

import '../../domain/media_time.dart';
import '../../domain/project.dart';
import 'timeline_layout.dart';
import 'timeline_row_move_gesture.dart';

/// The piece grabbed by a row move: its id, length and timeline start.
typedef RowPiece = ({String id, TimelineUs durationUs, TimelineUs startUs});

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
    this.partners = _none,
  });

  static TimelineUs _fromZero(TimelineUs durationUs) => TimelineUs.zero;
  static Map<String, TimelineUs> _none(Project project, String id) => const {};

  final RowMoveGesture gesture = RowMoveGesture();

  /// The piece under the finger ([x] is the timeline x of [local]).
  final RowPiece? Function(
    TimelineLayout layout,
    Offset local,
    double x,
    TimelineUs fingerUs,
  )
  locate;

  /// Edges of the row's other pieces, worth snapping to besides the shared
  /// targets of [TimelineSnapping].
  final Iterable<TimelineUs> Function(Project project, String id) rowEdges;

  /// Where the piece is drawn, where it lands for a snapped [startUs] and
  /// how long it is once landed (an audio dropped before 0 is cut).
  final ({
    TimelineUs startUs,
    TimelineUs landingUs,
    TimelineUs landingDurationUs,
  })
  Function(Project project, String id, TimelineUs startUs)
  place;

  /// Applies the drop to the project.
  final void Function(String id, TimelineUs startUs) commit;

  /// Earliest start of a piece of a given length: 0 unless the row lets
  /// pieces hang before the start.
  final TimelineUs Function(TimelineUs durationUs) minStartUs;

  /// The other pieces (audios or overlays) that move with piece [id], by
  /// id, at their timeline start: drawn following the finger too.
  final Map<String, TimelineUs> Function(Project project, String id) partners;
}
