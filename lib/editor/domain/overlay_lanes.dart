import 'overlay.dart';

/// Most rows the overlay track grows to; further overlays share the last one.
const maxOverlayLanes = 3;

/// The lane (row of the overlay track) of every overlay of [overlays], in
/// the same order. Overlays that overlap in time go to different lanes while
/// there are free ones, filled greedily by start time; past [maxLanes] an
/// overlay joins the lane that frees up first and is drawn over what is there.
List<int> assignOverlayLanes(
  List<Overlay> overlays, {
  int maxLanes = maxOverlayLanes,
}) {
  final order = [for (var i = 0; i < overlays.length; i++) i]
    ..sort((a, b) {
      final byStart = overlays[a].startUs.compareTo(overlays[b].startUs);
      return byStart != 0 ? byStart : a.compareTo(b);
    });
  final laneEnds = <int>[];
  final lanes = List.filled(overlays.length, 0);
  for (final index in order) {
    final overlay = overlays[index];
    var lane = laneEnds.indexWhere((end) => end <= overlay.startUs);
    if (lane < 0) {
      if (laneEnds.length < maxLanes) {
        lane = laneEnds.length;
        laneEnds.add(0);
      } else {
        lane = 0;
        for (var i = 1; i < laneEnds.length; i++) {
          if (laneEnds[i] < laneEnds[lane]) lane = i;
        }
      }
    }
    laneEnds[lane] = overlay.endUs > laneEnds[lane]
        ? overlay.endUs
        : laneEnds[lane];
    lanes[index] = lane;
  }
  return lanes;
}

/// How many lanes [lanes] (from [assignOverlayLanes]) use.
int laneCountOf(List<int> lanes) =>
    lanes.isEmpty ? 0 : lanes.reduce((a, b) => a > b ? a : b) + 1;

/// Lanes of the text row and of the picture row of the timeline: each kind
/// of overlay has its own row, with greedy sub-lanes for overlaps inside it.
class OverlayRowLanes {
  OverlayRowLanes._(this.lanes, this.textLaneCount, this.imageLaneCount);

  /// Lanes of [overlays] per kind (texts among texts, pictures among
  /// pictures), in list order.
  factory OverlayRowLanes.of(List<Overlay> overlays) {
    final lanes = List.filled(overlays.length, 0);
    final counts = <bool, int>{};
    for (final images in const [false, true]) {
      final indices = [
        for (var i = 0; i < overlays.length; i++)
          if (isImageOverlay(overlays[i]) == images) i,
      ];
      final kindLanes = assignOverlayLanes([
        for (final i in indices) overlays[i],
      ]);
      for (var k = 0; k < indices.length; k++) {
        lanes[indices[k]] = kindLanes[k];
      }
      counts[images] = laneCountOf(kindLanes);
    }
    return OverlayRowLanes._(lanes, counts[false]!, counts[true]!);
  }

  /// Lane of every overlay inside its own row.
  final List<int> lanes;
  final int textLaneCount;
  final int imageLaneCount;
}
