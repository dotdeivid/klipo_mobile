import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/ui/feature_registry.dart';
import '../../../core/features/ui/klipo_feature.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/project.dart';
import 'timeline_constants.dart';
import 'timeline_gesture_coordinator.dart';
import 'timeline_hit_test.dart';
import 'timeline_layout.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'tracks/audio_row_track.dart';
import 'tracks/clip_reorder_layer.dart';
import 'tracks/overlay_rows_track.dart';
import 'tracks/timeline_edge_buttons.dart';
import 'tracks/video_strip_track.dart';
import 'widgets/timeline_overlays.dart';

/// Thumbnail strip under a fixed, centered playhead, with a time ruler on
/// top, a button to mute every video before the first clip and one to add
/// videos after the last. Below it, the audio row: each audio at its own start
/// with silent gaps, dimmed past the video's end, where they are cut.
///
/// Dragging moves the strip and scrubs the preview, a fling keeps it moving,
/// and a pinch zooms around the playhead. Tapping a clip or audio selects
/// it; dragging one of its handles trims it. During playback the strip follows the
/// position. Scrolling only moves a transform: the tiles are rebuilt only
/// when the visible window crosses half a viewport.
class TimelineView extends ConsumerStatefulWidget {
  const TimelineView({super.key});

  @override
  ConsumerState<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends ConsumerState<TimelineView>
    with TickerProviderStateMixin {
  late final TimelineScrollController _scroll = TimelineScrollController(
    vsync: this,
    onScrub: (positionUs) =>
        ref.read(playbackProvider.notifier).scrubTo(positionUs),
    onBeginScrub: () => ref.read(playbackProvider.notifier).beginScrub(),
    onEndScrub: () => ref.read(playbackProvider.notifier).endScrub(),
  );
  late final TimelineGestureCoordinator _gestures = TimelineGestureCoordinator(
    ref: ref,
    scroll: _scroll,
    layout: () => _scroll.layout,
    selectedId: () => ref.read(editorProvider).selectedClipId,
    trimming: () => ref.read(editorProvider).trim != null,
    notify: (mutate) => setState(mutate),
    isMounted: () => mounted,
  );
  ReorderGesture get _reorder => _gestures.reorder;

  Project? _laidOutProject;

  // The layout of the last build, reused while nothing it depends on changes.
  TimelineLayout? _cachedLayout;
  Project? _layoutProject;
  TrimSession? _layoutTrim;
  double? _layoutPxPerSecond;
  List<TimelineRowKind> _layoutRows = const [];

  // Whether the last project asked was silent, reused until it changes.
  Project? _silentProject;
  bool _silent = false;

  /// Reached from [dispose], when this widget's ref can no longer be used.
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );

  @override
  void initState() {
    super.initState();
    _container; // Looked up while the element is still active.
  }

  @override
  void dispose() {
    // Gone mid-gesture (a rotation switching the layout, the route popped):
    // a held piece or a trim would keep edits and exporting blocked.
    final holding = _gestures.holding;
    final container = _container;
    final trimming = container.read(editorProvider).trim != null;
    if (holding || trimming) {
      Future.microtask(() {
        try {
          if (holding) container.read(reorderingProvider.notifier).set(false);
          if (trimming) {
            container.read(editorProvider.notifier).trims.endTrim();
          }
        } on StateError {
          // The whole scope went with it (the app closing): nothing to reset.
        }
      });
    }
    _gestures.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only what the timeline draws: selecting or editing something else
    // does not rebuild it.
    final project = ref.watch(editorProvider.select((s) => s.project));
    final trim = ref.watch(editorProvider.select((s) => s.trim));
    final selectedId = ref.watch(editorProvider.select((s) => s.selection?.id));
    final videoMuted = _isSilent(project);
    ref.listen(playbackProvider.select((s) => s.isPlaying), (_, isPlaying) {
      if (isPlaying) {
        _scroll.startFollow();
      } else {
        _scroll.stopFollow();
        _moveToReportedPosition();
      }
    });
    ref.listen(playbackPositionProvider, (_, positionUs) {
      _scroll.reportPosition(positionUs);
      if (!_scroll.isFollowing) _moveToReportedPosition();
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        _scroll.viewportWidth = constraints.maxWidth;
        // Zoom limits stay fixed while a trim changes the duration.
        if (_scroll.gesture != TimelineGesture.trim) {
          _scroll.updateZoomLimits(project.timelineEndUs);
        }
        final layout = _layoutFor(project, trim);
        if (!identical(_laidOutProject, project)) {
          _laidOutProject = project;
          // Edits can change the zoom limits: realign after this frame.
          SchedulerBinding.instance.addPostFrameCallback(
            (_) => _moveToReportedPosition(),
          );
        }
        // Constant per device, so zooming and edits reuse cached thumbnails.
        // Tiles are at most sqrt(2) times wider than tall.
        final shortEdgePx = math.min(
          TimelineMetrics.maxThumbnailShortEdgePx,
          (TimelineMetrics.stripHeight *
                  math.sqrt2 *
                  MediaQuery.devicePixelRatioOf(context))
              .ceil(),
        );

        return SizedBox(
          height: layout.height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _onTapUp,
            onScaleStart: _gestures.onScaleStart,
            onScaleUpdate: _gestures.onScaleUpdate,
            onScaleEnd: _gestures.onScaleEnd,
            onLongPressStart: _gestures.onLongPressStart,
            onLongPressMoveUpdate: _gestures.onLongPressMoveUpdate,
            onLongPressEnd: (_) => _gestures.endLongPress(),
            onLongPressCancel: _gestures.cancelLongPress,
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _scroll.movement,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(_scroll.stripLeftPx, 0),
                        child: child,
                      ),
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<int>(
                          valueListenable: _scroll.window,
                          builder: (context, window, _) => _buildTiles(
                            layout,
                            selectedId,
                            window,
                            shortEdgePx,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Outside the moving layer so they stay tappable wherever
                  // the strip is.
                  if (!_gestures.holding)
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _scroll.movement,
                        builder: (context, _) => TimelineEdgeButtons(
                          layout: layout,
                          rows: _rows,
                          stripLeftPx: _scroll.stripLeftPx,
                          viewportWidth: _scroll.viewportWidth,
                          videoMuted: videoMuted,
                          trimming: trim != null,
                        ),
                      ),
                    ),
                  if (_reorder.active)
                    Positioned.fill(
                      child: ClipReorderLayer(
                        layout: layout,
                        reorder: _reorder,
                        stripLeftPx: _scroll.stripLeftPx,
                        shortEdgePx: shortEdgePx,
                        onHeldGone: _gestures.cancelReorder,
                      ),
                    ),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _scroll.playheadShift,
                      builder: (context, child) => Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: Offset(
                            _scroll.halfViewport +
                                _scroll.playheadShift.value -
                                1,
                            0,
                          ),
                          child: child,
                        ),
                      ),
                      child: Playhead(height: layout.height),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Silent when muted or when every video is at 0 %.
  bool _isSilent(Project project) {
    if (!identical(_silentProject, project)) {
      _silentProject = project;
      _silent =
          project.videoMuted ||
          project.clips.every((clip) => clip.isImage || clip.volume == 0);
    }
    return _silent;
  }

  /// The layout of [project] and [trim] at the current zoom, rebuilt (and
  /// handed to the scroll controller) only when one of them, the zoom or the
  /// rows change.
  TimelineLayout _layoutFor(Project project, TrimSession? trim) {
    final rows = [for (final row in _rows) row.kind];
    final pxPerSecond = _scroll.pxPerSecond!;
    final cached = _cachedLayout;
    if (cached != null &&
        identical(_layoutProject, project) &&
        identical(_layoutTrim, trim) &&
        _layoutPxPerSecond == pxPerSecond &&
        listEquals(_layoutRows, rows)) {
      return cached;
    }
    // A pinch frame already built this layout for the gestures: reuse it.
    final onScreen = cached == null ? null : _scroll.layout;
    final layout =
        onScreen != null &&
            identical(onScreen.project, project) &&
            identical(onScreen.trim, trim) &&
            onScreen.pxPerSecond == pxPerSecond &&
            listEquals(onScreen.rows, rows)
        ? onScreen
        : TimelineLayout(
            project: project,
            rows: rows,
            pxPerSecond: pxPerSecond,
            tileExtentPx: TimelineMetrics.stripHeight,
            trim: trim,
          );
    _cachedLayout = layout;
    _layoutProject = project;
    _layoutTrim = trim;
    _layoutPxPerSecond = pxPerSecond;
    _layoutRows = rows;
    // The gestures measure against the layout on screen.
    _scroll.layout = layout;
    return layout;
  }

  /// The rows the enabled features provide, top to bottom.
  List<TimelineRow> get _rows => ref.read(featureRegistryProvider).timelineRows;

  void _moveToReportedPosition() {
    if (!mounted) return;
    _scroll.moveToReportedPosition(ref.read(playbackPositionProvider));
  }

  Widget _buildTiles(
    TimelineLayout layout,
    String? selectedId,
    int window,
    int shortEdgePx,
  ) {
    final halfViewport = _scroll.halfViewport;
    // Half a viewport of margin on each side of what is visible.
    final fromPx = (window - 2) * halfViewport;
    final toPx = (window + 3) * halfViewport;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: VideoStripTrack(
            layout: layout,
            fromPx: fromPx,
            toPx: toPx,
            shortEdgePx: shortEdgePx,
            selectedId: selectedId,
            reordering: _reorder.active,
          ),
        ),
        Positioned.fill(
          child: OverlayRowsTrack(
            layout: layout,
            rows: _rows,
            fromPx: fromPx,
            toPx: toPx,
            selectedId: selectedId,
            moving: _gestures.overlay,
            followerStartUs: _gestures.followerStartUs,
            hiddenIds: _reorder.active
                ? ClipReorderLayer.followerIds(layout)
                : const {},
          ),
        ),
        Positioned.fill(
          child: AudioRowTrack(
            layout: layout,
            fromPx: fromPx,
            toPx: toPx,
            selectedId: selectedId,
            moving: _gestures.audio,
            followerStartUs: _gestures.followerStartUs,
            onHeldGone: () => _gestures.endRowMove(_gestures.audioMove),
          ),
        ),
      ],
    );
  }

  void _onTapUp(TapUpDetails details) {
    final editor = ref.read(editorProvider);
    final target = TimelineHitTest.resolveTap(
      _scroll.layout,
      _scroll.timelineX(details.localPosition),
      details.localPosition.dy,
      trimming: editor.trim != null,
    );
    switch (target) {
      case TapSelect(:final id):
        ref.read(editorProvider.notifier).toggleSelection(id);
      case TapAdd(:final target):
        for (final row in _rows) {
          if (row.kind == target) row.onAdd(context, ref);
        }
      case TapClear():
        if (editor.selection != null) {
          ref.read(editorProvider.notifier).toggleSelection(null);
        }
    }
  }
}
