import 'dart:math' as math;

import '../../application/editor_controller.dart';
import '../../domain/clip.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';

/// A thumbnail slot inside a clip. [leftPx] is relative to the clip's left edge.
class TileSpan {
  const TileSpan({
    required this.timeUs,
    required this.leftPx,
    required this.widthPx,
  });

  /// Source time of the frame shown.
  final int timeUs;
  final double leftPx;
  final double widthPx;
}

/// A clip placed on the timeline with its tiles that fall in a window.
///
/// Usually the whole span is active. While a handle is dragged inward, the
/// span keeps its original extent and the part outside
/// [activeLeftPx]..[activeRightPx] is the media being trimmed away.
class ClipSpan {
  const ClipSpan({
    required this.clip,
    required this.leftPx,
    required this.widthPx,
    required this.activeLeftPx,
    required this.activeRightPx,
    required this.tiles,
  });

  final Clip clip;
  final double leftPx;
  final double widthPx;
  final double activeLeftPx;
  final double activeRightPx;
  final List<TileSpan> tiles;
}

/// Maps the project to pixels at a zoom level.
///
/// Thumbnails sit on a grid of source time whose step is a power of two
/// (in microseconds) close to one tile per [tileExtentPx]. Being aligned to the
/// source, not to the clip, the same frames are reused after trims and splits
/// and across nearby zoom levels.
///
/// During a [trim] the clips keep the positions of the project before the
/// drag; only the dragged clip changes, and the timeline closes up when the
/// drag ends.
class TimelineLayout {
  TimelineLayout({
    required Project project,
    required this.pxPerSecond,
    required this.tileExtentPx,
    this.trim,
  }) : project = trim?.base ?? project,
       _draft = project,
       stepUs = _stepFor(tileExtentPx / pxPerSecond * 1e6);

  /// Below this step thumbnails are decoded at the exact frame; above it the
  /// nearest key frame is close enough and much faster.
  static const exactFramesBelowUs = 1 << 19;

  /// The project whose positions are laid out.
  final Project project;
  final Project _draft;
  final double pxPerSecond;
  final double tileExtentPx;
  final TrimSession? trim;
  final int stepUs;

  double get pxPerUs => pxPerSecond / 1e6;

  double get totalWidthPx => project.durationUs * pxPerUs;

  bool get exactFrames => stepUs < exactFramesBelowUs;

  /// Clips intersecting [fromPx, toPx), with only the tiles inside it.
  List<ClipSpan> visibleClips(double fromPx, double toPx) {
    final spans = <ClipSpan>[];
    var clipStartUs = 0;
    for (final clip in project.clips) {
      final span = clip.id == trim?.clipId
          ? _trimmedSpan(clip, clipStartUs * pxPerUs, fromPx, toPx)
          : _span(
              clip,
              clip.startUs,
              clip.endUs,
              clipStartUs * pxPerUs,
              fromPx,
              toPx,
            );
      clipStartUs += clip.durationUs;
      if (span.leftPx + span.widthPx < fromPx) continue;
      if (span.leftPx >= toPx && clip.id != trim?.clipId) break;
      spans.add(span);
    }
    return spans;
  }

  /// The dragged clip: its edited range plus, when trimming inward, the
  /// media being removed, drawn where it was.
  ClipSpan _trimmedSpan(
    Clip base,
    double baseLeftPx,
    double fromPx,
    double toPx,
  ) {
    final edited = _draft.clips[_draft.indexOfClip(base.id)];
    switch (trim!.edge) {
      case TrimEdge.start:
        // The right edge stays; the left edge follows the handle.
        final fromUs = math.min(base.startUs, edited.startUs);
        final leftPx = baseLeftPx + (fromUs - base.startUs) * pxPerUs;
        return _span(
          edited,
          fromUs,
          edited.endUs,
          leftPx,
          fromPx,
          toPx,
          activeFromUs: edited.startUs,
        );
      case TrimEdge.end:
        final toUs = math.max(base.endUs, edited.endUs);
        return _span(
          edited,
          edited.startUs,
          toUs,
          baseLeftPx,
          fromPx,
          toPx,
          activeToUs: edited.endUs,
        );
    }
  }

  /// A span showing source [fromUs, toUs) at [leftPx]; the active part is
  /// [activeFromUs, activeToUs) (the whole span by default).
  ClipSpan _span(
    Clip clip,
    int fromUs,
    int toUs,
    double leftPx,
    double windowFromPx,
    double windowToPx, {
    int? activeFromUs,
    int? activeToUs,
  }) {
    return ClipSpan(
      clip: clip,
      leftPx: leftPx,
      widthPx: (toUs - fromUs) * pxPerUs,
      activeLeftPx: ((activeFromUs ?? fromUs) - fromUs) * pxPerUs,
      activeRightPx: ((activeToUs ?? toUs) - fromUs) * pxPerUs,
      tiles: _tiles(fromUs, toUs, windowFromPx - leftPx, windowToPx - leftPx),
    );
  }

  /// Tiles of source [fromUs, toUs) inside [windowFromPx, windowToPx),
  /// positioned relative to the span's left edge.
  List<TileSpan> _tiles(
    int fromUs,
    int toUs,
    double windowFromPx,
    double windowToPx,
  ) {
    final tiles = <TileSpan>[];
    final tileWidthPx = stepUs * pxPerUs;
    for (var k = fromUs ~/ stepUs; k <= (toUs - 1) ~/ stepUs; k++) {
      final leftPx = (k * stepUs - fromUs) * pxPerUs;
      if (leftPx + tileWidthPx < windowFromPx) continue;
      if (leftPx >= windowToPx) break;
      tiles.add(
        TileSpan(timeUs: k * stepUs, leftPx: leftPx, widthPx: tileWidthPx),
      );
    }
    return tiles;
  }

  static int _stepFor(double rawUs) {
    final exponent = (math.log(rawUs) / math.ln2).round().clamp(15, 26);
    return 1 << exponent;
  }
}
