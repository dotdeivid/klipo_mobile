import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/feature_registry.dart';
import '../../../core/features/klipo_feature.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../editor_actions.dart';
import 'audio_waveform.dart';
import 'thumbnail_tile.dart';
import 'timeline_constants.dart';
import 'timeline_gesture_coordinator.dart';
import 'timeline_hit_test.dart';
import 'timeline_layout.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'widgets/audio_bar.dart';
import 'widgets/overlay_chip.dart';
import 'widgets/ruler.dart';
import 'widgets/timeline_buttons.dart';
import 'widgets/timeline_overlays.dart';
import 'widgets/timeline_span_box.dart';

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
                        builder: (context, _) => _buildStripButtons(),
                      ),
                    ),
                  if (_reorder.active)
                    Positioned.fill(child: _buildReorder(shortEdgePx)),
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
    final totalPx = _layout.scrollWidthPx;
    final rulerFromPx = math.max(0.0, fromPx);
    final rulerToPx = math.min(totalPx, toPx);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (rulerToPx > rulerFromPx)
          Positioned(
            left: rulerFromPx,
            top: 0,
            width: rulerToPx - rulerFromPx,
            height: TimelineMetrics.rulerHeight,
            child: IgnorePointer(
              child: CustomPaint(
                painter: RulerPainter(
                  fromPx: rulerFromPx,
                  pxPerSecond: _layout.pxPerSecond,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        // While reordering, the clips are drawn as squares instead.
        for (final span
            in !_reorder.active
                ? _layout.visibleClips(fromPx, toPx)
                : const <ClipSpan>[])
          TimelineSpanBox(
            key: ValueKey(span.clip.id),
            span: span,
            pxPerUs: _layout.pxPerUs,
            selected: span.clip.id == _selectedClipId,
            top: TimelineMetrics.stripTop,
            height: TimelineMetrics.stripHeight,
            content: ClipRRect(
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final tile in span.tiles)
                    Positioned(
                      key: ValueKey(tile.slot),
                      left: tile.leftPx - TimelineMetrics.clipGapPx,
                      top: 0,
                      bottom: 0,
                      width: tile.widthPx + TimelineMetrics.tileOverlapPx,
                      child: ThumbnailTile(
                        uri: span.clip.sourceUri,
                        timeUs: tile.timeUs,
                        minShortEdgePx: shortEdgePx,
                        exact: _layout.exactFrames,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ..._buildPlaceholders(fromPx, toPx),
        ..._buildOverlays(fromPx, toPx),
        for (final span
            in _layout.hasRow(TimelineRowKind.audio)
                ? _layout.visibleAudios(fromPx, toPx)
                : const <ClipSpan>[])
          if (span.clip.id != _gestures.audio.pieceId)
            _audioBox(
              span,
              fromPx,
              toPx,
              selected: span.clip.id == _selectedClipId,
            ),
        if (_gestures.audio.active) ..._buildAudioMove(fromPx, toPx),
      ],
    );
  }

  /// The audio, text and picture rows' backgrounds: strips as long as the
  /// video, or as their own content when it goes further (see
  /// [TimelineLayout.rowEndPx]), also when the row is empty, where they
  /// invite to add something. Their taps are handled by the timeline.
  List<Widget> _buildPlaceholders(double fromPx, double toPx) {
    final project = _layout.project;
    final leftPx = math.max(0.0, fromPx);
    Widget? row(
      String key,
      TimelineRowKind kind,
      double top,
      double height,
      IconData icon,
      String label,
      bool empty,
    ) {
      final rightPx = math.min(toPx, _layout.rowEndPx(kind));
      if (rightPx <= leftPx) return null;
      return Positioned(
        key: ValueKey(key),
        left: leftPx,
        top: top,
        width: rightPx - leftPx,
        height: height,
        child: TimelineRowPlaceholder(
          icon: icon,
          label: label,
          empty: empty,
          showLabel: leftPx <= 0,
        ),
      );
    }

    return [
      for (final r in _rows)
        ?row(
          'placeholder-${r.kind.name}',
          r.kind,
          _layout.rowTop(r.kind),
          _layout.rowHeight(r.kind),
          r.icon,
          r.addLabel,
          switch (r.kind) {
            TimelineRowKind.audio => project.audios.isEmpty,
            TimelineRowKind.text => _layout.textLaneCount == 0,
            TimelineRowKind.image => _layout.imageLaneCount == 0,
          },
        ),
    ];
  }

  /// The text and picture rows: one chip per overlay in its lane of its own
  /// row; the held one follows the finger.
  List<Widget> _buildOverlays(double fromPx, double toPx) {
    final overlays = _layout.project.overlays;
    return [
      for (var i = 0; i < overlays.length; i++)
        // Only the chips in the window, like clips and audios; the held one
        // always stays so the gesture keeps its widget.
        if (_layout.overlayHasRow(i) &&
            (overlays[i].id == _gestures.overlay.pieceId ||
                TimelineHitTest.overlayInWindow(_layout, i, fromPx, toPx)))
          _overlayChip(i, _layout.overlayRowTop(i), _layout.overlayLanes[i]),
    ];
  }

  Widget _overlayChip(int index, double rowTop, int lane) {
    final span = _layout.overlaySpan(index);
    final id = span.overlay.id;
    final held = id == _gestures.overlay.pieceId;
    final leftPx = held
        ? _gestures.overlay.startUs * _layout.pxPerUs
        : span.leftPx;
    // Past the video's end the overlay is not exported.
    final cutFromPx = _layout.totalWidthPx - leftPx;
    return Positioned(
      key: ValueKey('overlay-$id'),
      left:
          (held ? _gestures.overlay.startUs * _layout.pxPerUs : span.leftPx) +
          TimelineMetrics.clipGapPx,
      top: TimelineMetrics.overlayLaneTop(rowTop, lane),
      width: math.max(0, span.widthPx - 2 * TimelineMetrics.clipGapPx),
      height: TimelineMetrics.overlayLaneHeight,
      child: OverlayChip(
        overlay: span.overlay,
        selected: held || id == _selectedClipId,
        cutFromPx: cutFromPx < span.widthPx ? cutFromPx : null,
      ),
    );
  }

  Widget _audioBox(
    ClipSpan span,
    double fromPx,
    double toPx, {
    bool selected = false,
  }) {
    return TimelineSpanBox(
      key: ValueKey(span.clip.id),
      span: span,
      pxPerUs: _layout.pxPerUs,
      selected: selected,
      top: _layout.audioTop,
      height: TimelineMetrics.audioHeight,
      content: AudioBar(
        name: span.clip.name ?? 'Audio',
        inset: selected
            ? TimelineMetrics.handleWidthPx + TimelineMetrics.handleBadgeGapPx
            : 8,
        waveform: AudioWaveform(
          uri: span.clip.sourceUri,
          fromUs: span.fromUs,
          pxPerUs: _layout.pxPerUs,
          visibleFromPx: fromPx - span.leftPx,
          visibleToPx: toPx - span.leftPx,
          color: Theme.of(context).colorScheme.onTertiaryContainer
              .withValues(alpha: TimelineMetrics.audioWaveformAlpha),
        ),
      ),
      // Past the video's end the audio is not played; before 0 (only while
      // it is dragged there) it is dropped on release.
      cutFromPx: _layout.totalWidthPx - span.leftPx,
      cutBeforePx: span.leftPx < 0 ? -span.leftPx : null,
    );
  }

  /// The held audio under the finger plus an outline where it would land.
  List<Widget> _buildAudioMove(double fromPx, double toPx) {
    final project = _layout.project;
    final index = project.indexOfAudio(_gestures.audio.pieceId!);
    if (index < 0) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _gestures.endRowMove(_gestures.audioMove),
      );
      return const [];
    }
    final pxPerUs = _layout.pxPerUs;
    final scheme = Theme.of(context).colorScheme;
    final original = _layout.visibleAudios(
      double.negativeInfinity,
      double.infinity,
    )[index];
    final held = ClipSpan(
      clip: original.clip,
      fromUs: original.fromUs,
      leftPx: _gestures.audio.startUs * pxPerUs,
      widthPx: original.widthPx,
      activeLeftPx: original.activeLeftPx,
      activeRightPx: original.activeRightPx,
      tiles: const [],
    );
    return [
      Positioned(
        left: _gestures.audio.landingUs * pxPerUs,
        top: _layout.audioTop,
        width: _gestures.audio.landingDurationUs * pxPerUs,
        height: TimelineMetrics.audioHeight,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primary.withValues(
                alpha: TimelineMetrics.audioLandingAlpha,
              ),
              border: Border.all(color: scheme.primary, width: 2),
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
            ),
          ),
        ),
      ),
      _audioBox(held, fromPx, toPx, selected: true),
    ];
  }

  /// The mute button before the first clip, the add buttons after the last
  /// clip and audio, placed where the strip currently is.
  Widget _buildStripButtons() {
    final stripLeftPx = _scroll.stripLeftPx;
    return Stack(
      children: [
        Positioned(
          left:
              stripLeftPx -
              TimelineMetrics.muteButtonGapPx -
              TimelineMetrics.muteButtonSizePx,
          top:
              TimelineMetrics.stripTop +
              (TimelineMetrics.stripHeight - TimelineMetrics.muteButtonSizePx) /
                  2,
          width: TimelineMetrics.muteButtonSizePx,
          height: TimelineMetrics.muteButtonSizePx,
          child: VideoMuteButton(
            muted: _videoMuted,
            onPressed: _trimming
                ? null
                : ref.read(editorProvider.notifier).toggleVideoMuted,
          ),
        ),
        Positioned(
          left:
              stripLeftPx +
              _layout.totalWidthPx +
              TimelineMetrics.addButtonGapPx,
          top: TimelineMetrics.stripTop,
          width:
              TimelineMetrics.stripHeight *
              TimelineMetrics.addButtonWidthFactor,
          height: TimelineMetrics.stripHeight,
          child: AddButton(
            onPressed: _trimming ? null : () => addVideos(context, ref),
          ),
        ),
        ..._buildJunctionButtons(stripLeftPx),
        // Each row's icon before its start, in line with the mute button.
        for (final r in _rows)
          Positioned(
            left:
                stripLeftPx -
                TimelineMetrics.muteButtonGapPx -
                TimelineMetrics.muteButtonSizePx,
            top:
                _layout.rowTop(r.kind) +
                (TimelineMetrics.audioHeight -
                        TimelineMetrics.muteButtonSizePx) /
                    2,
            width: TimelineMetrics.muteButtonSizePx,
            height: TimelineMetrics.muteButtonSizePx,
            child: RowIconButton(
              icon: r.icon,
              tooltip: r.addLabel,
              onPressed: _trimming ? null : () => r.onAdd(context, ref),
            ),
          ),
        // Like the video "+": one at the end of every row, past its strip.
        for (final r in _rows)
          Positioned(
            left:
                stripLeftPx +
                _layout.rowEndPx(r.kind) +
                TimelineMetrics.addButtonGapPx,
            top: _layout.rowTop(r.kind),
            width:
                TimelineMetrics.stripHeight *
                TimelineMetrics.addButtonWidthFactor,
            height: _layout.rowHeight(r.kind),
            child: AddButton(
              onPressed: _trimming ? null : () => r.onAdd(context, ref),
            ),
          ),
      ],
    );
  }

  /// The feature's button at each junction between two video clips, centered
  /// on the cut.
  List<Widget> _buildJunctionButtons(double stripLeftPx) {
    final action = ref.read(featureRegistryProvider).junctionAction;
    final project = _layout.project;
    if (action == null || _trimming) return const [];
    const size = TimelineMetrics.junctionButtonSizePx;
    return [
      for (var i = 0; i < project.clips.length - 1; i++)
        if (_junctionVisible(stripLeftPx, project, i))
          Positioned(
            key: ValueKey('junction-${project.clips[i].id}'),
            left:
                stripLeftPx +
                project.clipStartUs(i + 1) * _layout.pxPerUs -
                size / 2,
            top:
                TimelineMetrics.stripTop +
                (TimelineMetrics.stripHeight - size) / 2,
            width: size,
            height: size,
            child: JunctionButton(
              icon: (action.isActive?.call(project.clips[i]) ?? false)
                  ? (action.activeIcon ?? action.icon)
                  : action.icon,
              label: action.label,
              active: action.isActive?.call(project.clips[i]) ?? false,
              onPressed: () => action.onPressed(
                context,
                ref,
                project.clips[i],
                project.clips[i + 1],
              ),
            ),
          ),
    ];
  }

  bool _junctionVisible(double stripLeftPx, Project project, int index) {
    final x = stripLeftPx + project.clipStartUs(index + 1) * _layout.pxPerUs;
    return x > -TimelineMetrics.junctionButtonSizePx &&
        x < _scroll.viewportWidth + TimelineMetrics.junctionButtonSizePx;
  }

  /// The clips as squares in a row, the held one under the finger and the
  /// others making room where it would go.
  Widget _buildReorder(int shortEdgePx) {
    final project = _layout.project;
    final clips = project.clips;
    final from = clips.indexWhere((c) => c.id == _reorder.clipId);
    if (from < 0) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _gestures.cancelReorder(),
      );
      return const SizedBox.shrink();
    }
    _reorder.from = from;
    final stripLeftPx = _scroll.stripLeftPx;
    const stepPx = ReorderGesture.squareStepPx;
    final squares = <Widget>[];
    var rest = 0;
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (clip.id == _reorder.clipId) continue;
      final slot = rest < _reorder.to ? rest : rest + 1;
      rest++;
      squares.add(
        AnimatedPositioned(
          key: ValueKey(clip.id),
          duration: TimelineMetrics.reorderAnimation,
          curve: Curves.easeOutCubic,
          left: _reorder.settled
              ? _reorder.rowLeft + slot * stepPx
              : stripLeftPx + project.clipStartUs(i) * _layout.pxPerUs,
          top: TimelineMetrics.stripTop,
          width: _reorder.settled
              ? TimelineMetrics.stripHeight
              : clip.durationUs * _layout.pxPerUs -
                    2 * TimelineMetrics.clipGapPx,
          height: TimelineMetrics.stripHeight,
          child: ReorderSquare(clip: clip, shortEdgePx: shortEdgePx),
        ),
      );
    }
    // The held clip by id: the strip may have changed since it was picked.
    final held = clips.firstWhere((c) => c.id == _reorder.clipId);
    squares.add(
      AnimatedPositioned(
        key: ValueKey(held.id),
        // Follows the finger at once; only the first shrink is animated.
        duration: _reorder.settled
            ? Duration.zero
            : TimelineMetrics.reorderAnimation,
        left: _reorder.settled
            ? _reorder.fingerX - TimelineMetrics.stripHeight / 2
            : stripLeftPx +
                  project.clipStartUs(_reorder.from) * _layout.pxPerUs,
        top: TimelineMetrics.stripTop - TimelineMetrics.reorderHeldLiftPx,
        width: _reorder.settled
            ? TimelineMetrics.stripHeight
            : held.durationUs * _layout.pxPerUs - 2 * TimelineMetrics.clipGapPx,
        height: TimelineMetrics.stripHeight,
        child: ReorderSquare(clip: held, shortEdgePx: shortEdgePx, held: true),
      ),
    );
    return Stack(clipBehavior: Clip.none, children: squares);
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
