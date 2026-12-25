import '../../../core/features/klipo_feature.dart' show TimelineRowKind;
import '../../domain/project_edits.dart';
import 'timeline_constants.dart';
import 'timeline_layout.dart';

/// What a tap on the timeline means.
sealed class TapTarget {
  const TapTarget();
}

/// Toggle the selection of the clip, audio or overlay [id].
class TapSelect extends TapTarget {
  const TapSelect(this.id);
  final String id;
}

/// The tap hit an empty row, which is its own add button.
class TapAdd extends TapTarget {
  const TapAdd(this.target);
  final TimelineRowKind target;
}

/// The tap hit nothing: it clears the selection.
class TapClear extends TapTarget {
  const TapClear();
}

/// Pure hit-testing of the timeline, in timeline coordinates ([x] along the
/// scroll axis, [y] from the top of the view).
abstract final class TimelineHitTest {
  /// Whether timeline x [x] is over the stretched empty-row placeholders.
  static bool onPlaceholder(
    TimelineLayout layout,
    double x, {
    required bool trimming,
  }) => !trimming && x >= 0 && x <= layout.scrollWidthPx;

  /// Whether the overlay at [index] overlaps the window [fromPx, toPx].
  static bool overlayInWindow(
    TimelineLayout layout,
    int index,
    double fromPx,
    double toPx,
  ) {
    final span = layout.overlaySpan(index);
    return span.leftPx < toPx && span.leftPx + span.widthPx > fromPx;
  }

  /// Resolves a tap at ([x], [y]) to what it selects, adds or clears.
  static TapTarget resolveTap(
    TimelineLayout layout,
    double x,
    double y, {
    required bool trimming,
  }) {
    final project = layout.project;
    final cell = layout.overlayLaneAt(y);
    if (cell != null) {
      final index = x < 0
          ? -1
          : layout.overlayIndexAt(
              cell.images,
              cell.lane,
              (x / layout.pxPerUs).round(),
            );
      final emptyRow =
          (cell.images ? layout.imageLaneCount : layout.textLaneCount) == 0;
      if (index >= 0) return TapSelect(project.overlays[index].id);
      if (emptyRow && onPlaceholder(layout, x, trimming: trimming)) {
        return TapAdd(
          cell.images ? TimelineRowKind.image : TimelineRowKind.text,
        );
      }
      return const TapClear();
    }
    final onStrip =
        y >= TimelineMetrics.stripTop &&
        y <= TimelineMetrics.stripTop + TimelineMetrics.stripHeight;
    final onAudios = layout.onAudioRow(y);
    final positionUs = (x / layout.pxPerUs).round();
    final location = x < 0 || (onStrip && x >= layout.totalWidthPx)
        ? null
        : onStrip
        ? project.locate(positionUs)
        : onAudios
        ? project.locateAudio(positionUs)
        : null;
    if (location == null) {
      if (onAudios &&
          project.audios.isEmpty &&
          onPlaceholder(layout, x, trimming: trimming)) {
        return const TapAdd(TimelineRowKind.audio);
      }
      return const TapClear();
    }
    return TapSelect(
      onStrip
          ? project.clips[location.clipIndex].id
          : project.audios[location.clipIndex].id,
    );
  }
}
