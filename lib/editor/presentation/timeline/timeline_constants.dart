/// Tuned sizes, thresholds and durations of the timeline, in one place.
abstract final class TimelineMetrics {
  // Vertical layout (logical px).
  static const rulerHeight = 20.0;
  static const stripHeight = 56.0;
  static const stripTop = rulerHeight + 8;
  static const audioHeight = 40.0;

  /// Gap between rows.
  static const rowGapPx = 8.0;

  /// Rows, top to bottom: strip, audio, text, picture. All are always shown,
  /// empty ones as a placeholder stretched along the timeline.
  static const audioTop = stripTop + stripHeight + rowGapPx;
  static const textRowTop = audioTop + audioHeight + rowGapPx;
  static const overlayLaneHeight = 26.0;
  static const overlayLaneGapPx = 3.0;

  /// Height of an overlay row with [lanes] lanes; an empty row is one lane.
  static double overlayRowHeight(int lanes) {
    final count = lanes < 1 ? 1 : lanes;
    return count * overlayLaneHeight + (count - 1) * overlayLaneGapPx;
  }

  /// Top of the picture row under a text row of [textLanes] lanes.
  static double imageRowTopFor(int textLanes) =>
      textRowTop + overlayRowHeight(textLanes) + rowGapPx;

  /// Top of lane [lane] of a row starting at [rowTop].
  static double overlayLaneTop(double rowTop, int lane) =>
      rowTop + lane * (overlayLaneHeight + overlayLaneGapPx);

  /// Height of the whole timeline.
  static double heightFor(int textLanes, int imageLanes) =>
      imageRowTopFor(textLanes) + overlayRowHeight(imageLanes) + rowGapPx;

  // Strip and buttons.
  static const addButtonGapPx = 10.0;
  static const muteButtonSizePx = 36.0;
  static const muteButtonGapPx = 12.0;
  static const clipGapPx = 1.0;
  static const handleWidthPx = 14.0;
  static const handleHitSlopPx = 18.0;

  /// Vertical slop around a row when hit-testing its trim handles; the rows
  /// are close, so it must not reach the other row.
  static const handleRowSlopPx = 6.0;

  /// Extra gap between a selected clip's handle and the badges/labels next
  /// to it.
  static const handleBadgeGapPx = 4.0;

  /// Gap between the last audio and its add button.
  static const audioAddButtonGapPx = 10.0;

  /// Width of the add-videos button relative to the strip height.
  static const addButtonWidthFactor = 0.8;

  /// Corner radius of clips, audios and their frame.
  static const clipRadiusPx = 6.0;

  /// Slight overlap that hides seams between thumbnail tiles.
  static const tileOverlapPx = 0.5;

  // Zoom.
  static const defaultPxPerSecond = 56.0;
  static const maxPxPerSecond = 600.0;

  /// At the minimum zoom the whole project fits in this share of the viewport.
  static const minZoomViewportShare = 0.8;

  /// Shortest duration used to compute the minimum zoom.
  static const minZoomDurationSeconds = 0.1;

  // Scrolling.
  static const minFlingVelocity = 50.0;

  /// Gap kept between the travelling playhead and the right edge.
  static const playheadEdgeMarginPx = 24.0;

  /// Time the playhead takes to glide back to the center on pause.
  static const recenterDuration = Duration(milliseconds: 250);

  /// Longest extrapolation without a new native report.
  static const maxExtrapolationUs = 100000;

  /// Small backward corrections during playback are held, not drawn.
  static const maxHeldRegressionUs = 250000;

  // Thumbnails.
  /// Upper bound of the thumbnails' short edge, in device px.
  static const maxThumbnailShortEdgePx = 160;

  // Reorder.
  static const reorderGapPx = 6.0;
  static const reorderEdgePx = 48.0;
  static const reorderScrollPxPerTick = 10.0;
  static const reorderScrollTick = Duration(milliseconds: 16);
  static const reorderAnimation = Duration(milliseconds: 180);

  /// How far above the row the held square is lifted.
  static const reorderHeldLiftPx = 6.0;

  /// How close, in logical px, a dragged audio's edge snaps to the playhead
  /// or to another edge.
  static const audioSnapPx = 10.0;

  // Alpha values.
  static const audioLandingAlpha = 0.15;

  /// Background of a row that already holds items.
  static const rowBackgroundAlpha = 0.4;
  static const rulerDotAlpha = 0.6;
  static const fadeShadeAlpha = 0.45;
  static const cutShadeAlpha = 0.65;
  static const inkContrastAlpha = 0.7;
  static const audioWaveformAlpha = 0.35;
}
