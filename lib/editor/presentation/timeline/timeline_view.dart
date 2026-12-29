import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/feature_registry.dart';
import '../../../core/features/klipo_feature.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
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
    selectedId: () => _selectedClipId,
    trimming: () => _trimming,
    notify: (mutate) => setState(mutate),
    isMounted: () => mounted,
  );
  ReorderGesture get _reorder => _gestures.reorder;

  Project? _laidOutProject;
  EditorSelection? _selection;
  String? get _selectedClipId => _selection?.id;
  bool _videoMuted = false;
  bool _trimming = false;

  @override
  void dispose() {
    _gestures.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = ref.watch(editorProvider);
    final project = editor.project;
    _selection = editor.selection;
    // Silent when muted or when every video is at 0 %.
    _videoMuted =
        project.videoMuted ||
        project.clips.every((clip) => clip.isImage || clip.volume == 0);
    _trimming = editor.trim != null;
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
        _scroll.layout = TimelineLayout(
          project: project,
          rows: _rows.map((row) => row.kind).toList(),
          pxPerSecond: _scroll.pxPerSecond!,
          tileExtentPx: TimelineMetrics.stripHeight,
          trim: editor.trim,
        );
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
          height: _layout.height,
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
                          builder: (context, window, _) =>
                              _buildTiles(window, shortEdgePx),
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
                          layout: _layout,
                          rows: _rows,
                          stripLeftPx: _scroll.stripLeftPx,
                          viewportWidth: _scroll.viewportWidth,
                          videoMuted: _videoMuted,
                          trimming: _trimming,
                        ),
                      ),
                    ),
                  if (_reorder.active)
                    Positioned.fill(
                      child: ClipReorderLayer(
                        layout: _layout,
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
                      child: Playhead(height: _layout.height),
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

  TimelineLayout get _layout => _scroll.layout;

  /// The rows the enabled features provide, top to bottom.
  List<TimelineRow> get _rows => ref.read(featureRegistryProvider).timelineRows;

  void _moveToReportedPosition() {
    if (!mounted) return;
    _scroll.moveToReportedPosition(ref.read(playbackPositionProvider));
  }

  Widget _buildTiles(int window, int shortEdgePx) {
    final halfViewport = _scroll.halfViewport;
    // Half a viewport of margin on each side of what is visible.
    final fromPx = (window - 2) * halfViewport;
    final toPx = (window + 3) * halfViewport;
    final layout = _layout;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: VideoStripTrack(
            layout: layout,
            fromPx: fromPx,
            toPx: toPx,
            shortEdgePx: shortEdgePx,
            selectedId: _selectedClipId,
            reordering: _reorder.active,
          ),
        ),
        Positioned.fill(
          child: OverlayRowsTrack(
            layout: layout,
            rows: _rows,
            fromPx: fromPx,
            toPx: toPx,
            selectedId: _selectedClipId,
            moving: _gestures.overlay,
          ),
        ),
        Positioned.fill(
          child: AudioRowTrack(
            layout: layout,
            fromPx: fromPx,
            toPx: toPx,
            selectedId: _selectedClipId,
            moving: _gestures.audio,
            onHeldGone: () => _gestures.endRowMove(_gestures.audioMove),
          ),
        ),
      ],
    );
  }

  void _onTapUp(TapUpDetails details) {
    final target = TimelineHitTest.resolveTap(
      _layout,
      _scroll.timelineX(details.localPosition),
      details.localPosition.dy,
      trimming: _trimming,
    );
    switch (target) {
      case TapSelect(:final id):
        ref.read(editorProvider.notifier).toggleSelection(id);
      case TapAdd(:final target):
        for (final row in _rows) {
          if (row.kind == target) row.onAdd(context, ref);
        }
      case TapClear():
        if (_selection != null) {
          ref.read(editorProvider.notifier).toggleSelection(null);
        }
    }
  }
}
