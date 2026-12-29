import 'dart:math' as math;

import '../../../core/features/klipo_feature.dart' show TimelineRowKind;
import '../../application/editor_controller.dart';
import '../../domain/clip.dart';
import '../../domain/project.dart';
import '../../domain/overlay_lanes.dart';
import '../../domain/project_edits.dart';
import 'timeline_constants.dart';

/// A thumbnail slot inside a clip. [leftPx] is relative to the clip's left edge.
class TileSpan {
  const TileSpan({
    required this.slot,
    required this.timeUs,
    required this.leftPx,
    required this.widthPx,
  });

  /// Position on the source time grid: unique within a clip.
  final int slot;

  /// Source time of the frame shown.
  final int timeUs;
  final double leftPx;
  final double widthPx;
}

/// A clip or audio placed on the timeline, with the tiles of a clip that
/// fall in a window (audios have none).
///
/// Usually the whole span is active. While a handle is dragged inward, the
/// span keeps its original extent and the part outside
/// [activeLeftPx]..[activeRightPx] is the media being trimmed away.
class ClipSpan<C extends Clip> {
  const ClipSpan({
    required this.clip,
    required this.fromUs,
    required this.leftPx,
    required this.widthPx,
    required this.activeLeftPx,
    required this.activeRightPx,
    required this.tiles,
  });

  final C clip;

  /// Source time at the span's left edge.
  final int fromUs;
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
    required this.rows,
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

  /// The rows shown under the strip, top to bottom. A kind that is not here
  /// has no row: nothing of it is drawn or hit, and the others close the gap.
  final List<TimelineRowKind> rows;

  double get pxPerUs => pxPerSecond / 1e6;

  /// Lane of every overlay of [project] inside its own row (texts and
  /// pictures have one each), in list order. Laid out from the project
  /// before a trim, so the rows do not move during the drag.
  late final OverlayRowLanes _rowLanes = OverlayRowLanes.of(project.overlays);

  List<int> get overlayLanes => _rowLanes.lanes;

  int get textLaneCount => _rowLanes.textLaneCount;

  int get imageLaneCount => _rowLanes.imageLaneCount;

  late final ({Map<TimelineRowKind, double> tops, double height}) _plan =
      _layOutRows();

  Map<TimelineRowKind, double> get _tops => _plan.tops;

  /// Height of the whole timeline.
  double get height => _plan.height;

  ({Map<TimelineRowKind, double> tops, double height}) _layOutRows() {
    final tops = <TimelineRowKind, double>{};
    var top = TimelineMetrics.firstRowTop;
    for (final kind in rows) {
      tops[kind] = top;
      top += _heightOf(kind) + TimelineMetrics.rowGapPx;
    }
    return (tops: tops, height: top);
  }

  double _heightOf(TimelineRowKind kind) => switch (kind) {
    TimelineRowKind.audio => TimelineMetrics.audioHeight,
    TimelineRowKind.text => TimelineMetrics.overlayRowHeight(textLaneCount),
    TimelineRowKind.image => TimelineMetrics.overlayRowHeight(imageLaneCount),
  };

  bool hasRow(TimelineRowKind kind) => _tops.containsKey(kind);

  /// Top and height of the row of [kind], which must be in [rows].
  double rowTop(TimelineRowKind kind) => _tops[kind]!;
  double rowHeight(TimelineRowKind kind) => _heightOf(kind);

  double get audioTop => _tops[TimelineRowKind.audio] ?? 0;

  double get textRowTop => _tops[TimelineRowKind.text] ?? 0;

  double get imageRowTop => _tops[TimelineRowKind.image] ?? 0;

  /// The row of overlay [index].
  TimelineRowKind overlayRowKind(int index) =>
      isImageOverlay(project.overlays[index])
      ? TimelineRowKind.image
      : TimelineRowKind.text;

  /// Whether overlay [index] has a row to be drawn in.
  bool overlayHasRow(int index) => hasRow(overlayRowKind(index));

  /// Top of the row that holds overlay [index].
  double overlayRowTop(int index) => rowTop(overlayRowKind(index));

  /// Left and width of overlay [index] in px; the dragged one shows its
  /// edited range.
  ({double leftPx, double widthPx, Overlay overlay}) overlaySpan(int index) {
    final base = project.overlays[index];
    final shown = base.id == trim?.clipId
        ? _draft.findOverlay(base.id) ?? base
        : base;
    return (
      leftPx: shown.startUs * pxPerUs,
      widthPx: shown.durationUs * pxPerUs,
      overlay: shown,
    );
  }

  /// Index of the topmost overlay of lane [lane] of the picture row
  /// ([images]) or of the text row showing at [positionUs], or -1.
  int overlayIndexAt(bool images, int lane, int positionUs) {
    for (var i = project.overlays.length - 1; i >= 0; i--) {
      final overlay = project.overlays[i];
      if (isImageOverlay(overlay) == images &&
          overlayLanes[i] == lane &&
          overlay.startUs <= positionUs &&
          positionUs < overlay.endUs) {
        return i;
      }
    }
    return -1;
  }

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

  double get totalWidthPx => project.durationUs * pxPerUs;

  /// How far the timeline scrolls: to the end of the video, the audios or the
  /// overlays, whichever is furthest.
  double get scrollWidthPx {
    // Rows stretch to the furthest content, overlays included, so an overlay
    // past the video's end still sits inside its row.
    var endUs = project.timelineEndUs;
    for (final overlay in project.overlays) {
      if (overlay.endUs > endUs) endUs = overlay.endUs;
    }
    return endUs * pxPerUs;
  }

  /// Where row [kind]'s strip ends: at the video's end, or further when an
  /// item of that row passes it; each row on its own. During a trim the
  /// dragged item counts as edited, so the strip and its "+" make room for
  /// it.
  double rowEndPx(TimelineRowKind kind) => math.max(
    videoEndPx,
    math.max(_rowEndUs(project, kind), _rowEndUs(_draft, kind)) * pxPerUs,
  );

  /// Where the video strip ends, including a clip being stretched.
  double get videoEndPx =>
      math.max(project.durationUs, _draft.durationUs) * pxPerUs;

  static int _rowEndUs(Project project, TimelineRowKind kind) {
    switch (kind) {
      case TimelineRowKind.audio:
        return project.audiosDurationUs;
      case TimelineRowKind.text || TimelineRowKind.image:
        final images = kind == TimelineRowKind.image;
        var endUs = 0;
        for (final overlay in project.overlays) {
          if (isImageOverlay(overlay) == images && overlay.endUs > endUs) {
            endUs = overlay.endUs;
          }
        }
        return endUs;
    }
  }

  /// Where the audio row ends; it may pass the video's end.
  double get audiosWidthPx => project.audiosDurationUs * pxPerUs;

  bool get exactFrames => stepUs < exactFramesBelowUs;

  /// Clips intersecting [fromPx, toPx), with only the tiles inside it.
  List<ClipSpan<VisualClip>> visibleClips(double fromPx, double toPx) =>
      _visible(project.clips, fromPx, toPx, withTiles: true);

  /// Audios intersecting [fromPx, toPx).
  List<ClipSpan<AudioClip>> visibleAudios(double fromPx, double toPx) =>
      _visible(project.audios, fromPx, toPx, withTiles: false);

  List<ClipSpan<C>> _visible<C extends Clip>(
    List<C> track,
    double fromPx,
    double toPx, {
    required bool withTiles,
  }) {
    final spans = <ClipSpan<C>>[];
    var runningUs = 0;
    for (final clip in track) {
      // Clips are back to back; audios sit at their own start, with gaps.
      final clipStartUs = switch (clip) {
        AudioClip() => clip.timelineStartUs,
        VisualClip() => runningUs,
      };
      // An audio slid before the start shows only what plays, from 0.
      final hiddenUs = math.max(0, -clipStartUs);
      final span = clip.id == trim?.clipId
          ? _trimmedSpan(clip, clipStartUs, fromPx, toPx, withTiles)
          : _span(
              clip,
              clip.startUs + clip.sourceOffset(hiddenUs),
              clip.endUs,
              (clipStartUs + hiddenUs) * pxPerUs,
              fromPx,
              toPx,
              withTiles: withTiles,
            );
      runningUs += clip.durationUs;
      if (span.leftPx + span.widthPx < fromPx) continue;
      if (span.leftPx >= toPx && clip.id != trim?.clipId) break;
      spans.add(span);
    }
    return spans;
  }

  /// The dragged clip: its edited range plus, when trimming inward, the
  /// media being removed, drawn where it was.
  ClipSpan<C> _trimmedSpan<C extends Clip>(
    C clip,
    int clipStartUs,
    double fromPx,
    double toPx,
    bool withTiles,
  ) {
    final edited = _draft.findClip(clip.id)! as C;
    // An audio slid before 0 shows only what is after 0; its start is
    // trimmed from there (see audioFromZero).
    final hiddenUs = math.max(0, -clipStartUs);
    final Clip base = clip is AudioClip ? audioFromZero(clip) : clip;
    final baseLeftPx = (clipStartUs + hiddenUs) * pxPerUs;
    switch (trim!.edge) {
      case TrimEdge.start:
        // The right edge stays; the left edge follows the handle.
        final fromUs = math.min(base.startUs, edited.startUs);
        final leftPx =
            baseLeftPx +
            base.curve.timelineOffsetOf((fromUs - base.startUs).toDouble()) *
                pxPerUs;
        return _span(
          edited,
          fromUs,
          edited.endUs,
          leftPx,
          fromPx,
          toPx,
          withTiles: withTiles,
          activeFromUs: edited.startUs,
        );
      case TrimEdge.end:
        final toUs = math.max(base.endUs, edited.endUs);
        return _span(
          edited,
          edited.startUs + edited.sourceOffset(hiddenUs),
          toUs,
          baseLeftPx,
          fromPx,
          toPx,
          withTiles: withTiles,
          activeToUs: edited.endUs,
        );
    }
  }

  /// A span showing source [fromUs, toUs) at [leftPx]; the active part is
  /// [activeFromUs, activeToUs) (the whole span by default).
  ClipSpan<C> _span<C extends Clip>(
    C clip,
    int fromUs,
    int toUs,
    double leftPx,
    double windowFromPx,
    double windowToPx, {
    required bool withTiles,
    int? activeFromUs,
    int? activeToUs,
  }) {
    // Source time is drawn shorter where the clip is faster: the position
    // of a source time follows the speed curve.
    double px(int sourceUs) =>
        clip.curve.timelineOffsetOf((sourceUs - clip.startUs).toDouble()) *
        pxPerUs;
    final fromPx = px(fromUs);
    return ClipSpan<C>(
      clip: clip,
      fromUs: fromUs,
      leftPx: leftPx,
      widthPx: px(toUs) - fromPx,
      activeLeftPx: px(activeFromUs ?? fromUs) - fromPx,
      activeRightPx: px(activeToUs ?? toUs) - fromPx,
      tiles: withTiles
          ? _tiles(
              fromUs,
              toUs,
              windowFromPx - leftPx,
              windowToPx - leftPx,
              still: clip.isImage,
              px: (us) => px(us) - fromPx,
              // Tiles of about the same width at any speed.
              step: clip.averageSpeed == 1
                  ? stepUs
                  : _stepFor(stepUs * clip.averageSpeed),
            )
          : const [],
    );
  }

  /// Tiles of source [fromUs, toUs), one per [step] of source, inside
  /// [windowFromPx, windowToPx), positioned relative to the span's left
  /// edge. A [still] picture shows the same frame in every tile.
  List<TileSpan> _tiles(
    int fromUs,
    int toUs,
    double windowFromPx,
    double windowToPx, {
    required bool still,
    required double Function(int sourceUs) px,
    required int step,
  }) {
    final tiles = <TileSpan>[];
    for (var k = fromUs ~/ step; k <= (toUs - 1) ~/ step; k++) {
      final leftPx = px(k * step);
      final tileWidthPx = px((k + 1) * step) - leftPx;
      if (leftPx + tileWidthPx < windowFromPx) continue;
      if (leftPx >= windowToPx) break;
      tiles.add(
        TileSpan(
          slot: k,
          timeUs: still ? 0 : k * step,
          leftPx: leftPx,
          widthPx: tileWidthPx,
        ),
      );
    }
    return tiles;
  }

  static int _stepFor(double rawUs) {
    final exponent = (math.log(rawUs) / math.ln2).round().clamp(15, 26);
    return 1 << exponent;
  }
}
