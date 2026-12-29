import '../../../core/features/ui/klipo_feature.dart' show TimelineRowKind;
import '../../domain/media_time.dart';
import '../../domain/overlay.dart' show OverlayRows;
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import 'timeline_constants.dart';

/// Where the rows under the strip sit: their tops and heights, which lane or
/// row a y falls in, and where each row's content ends.
class RowsGeometry {
  RowsGeometry({
    required this.rows,
    required this.textLaneCount,
    required this.imageLaneCount,
  }) {
    var top = TimelineMetrics.firstRowTop;
    for (final kind in rows) {
      _tops[kind] = top;
      top += rowHeight(kind) + TimelineMetrics.rowGapPx;
    }
    height = top;
  }

  /// The rows shown under the strip, top to bottom.
  final List<TimelineRowKind> rows;
  final int textLaneCount;
  final int imageLaneCount;

  final _tops = <TimelineRowKind, double>{};

  /// Height of the whole timeline.
  late final double height;

  bool hasRow(TimelineRowKind kind) => _tops.containsKey(kind);

  /// Top of the row of [kind], which must be in [rows].
  double rowTop(TimelineRowKind kind) => _tops[kind]!;

  double rowHeight(TimelineRowKind kind) => switch (kind) {
    TimelineRowKind.audio => TimelineMetrics.audioHeight,
    TimelineRowKind.text => TimelineMetrics.overlayRowHeight(textLaneCount),
    TimelineRowKind.image => TimelineMetrics.overlayRowHeight(imageLaneCount),
  };

  double get audioTop => _tops[TimelineRowKind.audio] ?? 0;

  double get textRowTop => _tops[TimelineRowKind.text] ?? 0;

  double get imageRowTop => _tops[TimelineRowKind.image] ?? 0;

  /// Row and lane under [localY] (widget space), or null when it is not on
  /// a lane of the text or picture row.
  ({bool images, int lane})? overlayLaneAt(double localY) {
    final texts = hasRow(TimelineRowKind.text)
        ? _laneIn(localY, textRowTop, textLaneCount)
        : null;
    if (texts != null) return (images: false, lane: texts);
    final images = hasRow(TimelineRowKind.image)
        ? _laneIn(localY, imageRowTop, imageLaneCount)
        : null;
    return images == null ? null : (images: true, lane: images);
  }

  static int? _laneIn(double localY, double rowTop, int laneCount) {
    final fromTop = localY - rowTop;
    const step =
        TimelineMetrics.overlayLaneHeight + TimelineMetrics.overlayLaneGapPx;
    final lane = (fromTop / step).floor();
    if (fromTop < 0 ||
        lane >= (laneCount < 1 ? 1 : laneCount) ||
        fromTop - lane * step > TimelineMetrics.overlayLaneHeight) {
      return null;
    }
    return lane;
  }

  /// Whether [localY] is on the audio row.
  bool onAudioRow(double localY) =>
      hasRow(TimelineRowKind.audio) &&
      localY >= audioTop &&
      localY <= audioTop + TimelineMetrics.audioHeight;

  /// Where the content of row [kind] of [project] ends, in microseconds.
  static TimelineUs rowEnd(Project project, TimelineRowKind kind) {
    switch (kind) {
      case TimelineRowKind.audio:
        return project.audiosDurationUs;
      case TimelineRowKind.text || TimelineRowKind.image:
        final images = kind == TimelineRowKind.image;
        var endUs = TimelineUs.zero;
        for (final overlay in project.overlays) {
          if ((overlay.content.rowKind == OverlayRows.image) == images &&
              overlay.endUs > endUs) {
            endUs = overlay.endUs;
          }
        }
        return endUs;
    }
  }
}
