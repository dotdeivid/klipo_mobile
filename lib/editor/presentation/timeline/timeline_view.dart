import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/clip.dart' as domain;

import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import '../editor_actions.dart';
import 'audio_waveform.dart';
import 'thumbnail_tile.dart';
import 'timeline_constants.dart';
import 'timeline_audio_move_gesture.dart';
import 'timeline_layout.dart';
import 'timeline_reorder_gesture.dart';
import 'timeline_scroll_controller.dart';
import 'timeline_trim_gesture.dart';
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
  final _trimGesture = TrimGesture();
  final _reorder = ReorderGesture();
  final _audioMove = AudioMoveGesture();
  final _overlayMove = AudioMoveGesture();
  Timer? _reorderScroll;

  /// A clip or an audio is held: other fingers neither pinch nor scroll.
  bool get _holding =>
      _reorder.active || _audioMove.active || _overlayMove.active;

  Project? _laidOutProject;
  String? _selectedClipId;
  bool _videoMuted = false;
  bool _trimming = false;

  @override
  void dispose() {
    _reorderScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = ref.watch(editorProvider);
    final project = editor.project;
    _selectedClipId = editor.selectedClipId;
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
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            onLongPressStart: _onLongPressStart,
            onLongPressMoveUpdate: _onLongPressMoveUpdate,
            onLongPressEnd: (_) => _endLongPress(),
            onLongPressCancel: _cancelLongPress,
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
                  if (!_holding)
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
        ..._buildPlaceholders(rulerFromPx, rulerToPx),
        ..._buildOverlays(fromPx, toPx),
        for (final span in _layout.visibleAudios(fromPx, toPx))
          if (span.clip.id != _audioMove.audioId)
            _audioBox(
              span,
              fromPx,
              toPx,
              selected: span.clip.id == _selectedClipId,
            ),
        if (_audioMove.active) ..._buildAudioMove(fromPx, toPx),
      ],
    );
  }

  /// The audio, text and picture rows' backgrounds: strips stretched along
  /// the whole timeline, also when the row is empty, where they invite to
  /// add something. Their taps are handled by the timeline.
  List<Widget> _buildPlaceholders(double fromPx, double toPx) {
    if (toPx <= fromPx) return const [];
    final project = _layout.project;
    Widget row(
      String key,
      double top,
      double height,
      IconData icon,
      String label,
      bool empty,
    ) => Positioned(
      key: ValueKey(key),
      left: fromPx,
      top: top,
      width: toPx - fromPx,
      height: height,
      child: TimelineRowPlaceholder(
        icon: icon,
        label: label,
        empty: empty,
        showLabel: fromPx <= 0,
      ),
    );
    return [
      row(
        'placeholder-audio',
        _layout.audioTop,
        TimelineMetrics.audioHeight,
        Icons.music_note_outlined,
        'Agregar audio',
        project.audios.isEmpty,
      ),
      row(
        'placeholder-text',
        _layout.textRowTop,
        TimelineMetrics.overlayRowHeight(_layout.textLaneCount),
        Icons.title,
        'Agregar texto',
        _layout.textLaneCount == 0,
      ),
      row(
        'placeholder-image',
        _layout.imageRowTop,
        TimelineMetrics.overlayRowHeight(_layout.imageLaneCount),
        Icons.image_outlined,
        'Agregar imagen',
        _layout.imageLaneCount == 0,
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
        if (overlays[i].id == _overlayMove.audioId ||
            _overlayInWindow(i, fromPx, toPx))
          _overlayChip(i, _layout.overlayRowTop(i), _layout.overlayLanes[i]),
    ];
  }

  bool _overlayInWindow(int index, double fromPx, double toPx) {
    final span = _layout.overlaySpan(index);
    return span.leftPx < toPx && span.leftPx + span.widthPx > fromPx;
  }

  Widget _overlayChip(int index, double rowTop, int lane) {
    final span = _layout.overlaySpan(index);
    final id = span.overlay.id;
    final held = id == _overlayMove.audioId;
    final leftPx = held ? _overlayMove.startUs * _layout.pxPerUs : span.leftPx;
    // Past the video's end the overlay is not exported.
    final cutFromPx = _layout.totalWidthPx - leftPx;
    return Positioned(
      key: ValueKey('overlay-$id'),
      left:
          (held ? _overlayMove.startUs * _layout.pxPerUs : span.leftPx) +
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
      // Past the video's end the audio is not played.
      cutFromPx: _layout.totalWidthPx - span.leftPx,
    );
  }

  /// The held audio under the finger plus an outline where it would land.
  List<Widget> _buildAudioMove(double fromPx, double toPx) {
    final project = _layout.project;
    final index = project.indexOfAudio(_audioMove.audioId!);
    if (index < 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _endAudioMove());
      return const [];
    }
    final audio = project.audios[index];
    final pxPerUs = _layout.pxPerUs;
    final scheme = Theme.of(context).colorScheme;
    final original = _layout.visibleAudios(
      double.negativeInfinity,
      double.infinity,
    )[index];
    final held = ClipSpan(
      clip: original.clip,
      fromUs: original.fromUs,
      leftPx: _audioMove.startUs * pxPerUs,
      widthPx: original.widthPx,
      activeLeftPx: original.activeLeftPx,
      activeRightPx: original.activeRightPx,
      tiles: const [],
    );
    return [
      Positioned(
        left: _audioMove.landingUs * pxPerUs,
        top: _layout.audioTop,
        width: audio.durationUs * pxPerUs,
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
        // Like the video "+": one at the end of every row, past its strip.
        for (final (top, height, onPressed) in [
          (
            _layout.audioTop,
            TimelineMetrics.audioHeight,
            _trimming ? null : () => addAudio(context, ref),
          ),
          (
            _layout.textRowTop,
            TimelineMetrics.overlayRowHeight(_layout.textLaneCount),
            _trimming ? null : () => addTextOverlay(context, ref),
          ),
          (
            _layout.imageRowTop,
            TimelineMetrics.overlayRowHeight(_layout.imageLaneCount),
            _trimming ? null : () => addImageOverlay(context, ref),
          ),
        ])
          Positioned(
            left:
                stripLeftPx +
                _layout.scrollWidthPx +
                TimelineMetrics.addButtonGapPx,
            top: top,
            width:
                TimelineMetrics.stripHeight *
                TimelineMetrics.addButtonWidthFactor,
            height: height,
            child: AddButton(onPressed: onPressed),
          ),
      ],
    );
  }

  // Reordering

  /// Holding a video clip lifts it: every clip shrinks to a square and the
  /// held one follows the finger until it is dropped.
  void _onLongPressStart(LongPressStartDetails details) {
    final project = _layout.project;
    final y = details.localPosition.dy;
    if (_trimming || _scroll.gesture != TimelineGesture.none) return;
    // A finger resting on a trim handle wins over the trim's own gesture
    // after a while; it keeps trimming instead of moving the clip.
    final edge = _handleAt(details.localPosition);
    if (edge != null) {
      _trimGesture.fromLongPress = true;
      _beginTrim(edge, details.localPosition.dx);
      return;
    }
    if (_layout.overlayLaneAt(y) != null) {
      _beginOverlayMove(details.localPosition);
      return;
    }
    if (_layout.onAudioRow(y)) {
      _beginAudioMove(details.localPosition);
      return;
    }
    if (project.clips.length < 2 ||
        y < TimelineMetrics.stripTop ||
        y > TimelineMetrics.stripTop + TimelineMetrics.stripHeight) {
      return;
    }
    final x = _scroll.timelineX(details.localPosition);
    if (x < 0 || x >= _layout.totalWidthPx) return;
    final location = project.locate((x / _layout.pxPerUs).round());
    if (location == null) return;
    _scroll.stopFling();
    _scroll.stopFollow();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
    final fingerX = details.localPosition.dx;
    setState(() {
      _reorder.begin(
        id: project.clips[location.clipIndex].id,
        index: location.clipIndex,
        fingerX: fingerX,
      );
    });
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reorder.active) {
        setState(() => _reorder.settled = true);
      }
    });
    _reorderScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => _scrollReorderRow(),
    );
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (_trimGesture.fromLongPress) {
      _updateTrim(details.localPosition.dx);
      return;
    }
    if (_audioMove.active) {
      _audioMove.fingerX = details.localPosition.dx;
      _updateAudioMove();
      return;
    }
    if (_overlayMove.active) {
      _overlayMove.fingerX = details.localPosition.dx;
      _updateOverlayMove();
      return;
    }
    if (!_reorder.active) return;
    setState(() {
      _reorder.fingerX = details.localPosition.dx;
      _reorder.to = _reorder.targetIndex(_layout.project.clips.length);
    });
  }

  /// With the finger near an edge, moves the row the other way so far
  /// clips come into reach.
  void _scrollReorderRow() {
    if (!_reorder.active) return;
    final count = _layout.project.clips.length;
    final left = _reorder.scrolledRowLeft(
      count: count,
      viewportWidth: _scroll.viewportWidth,
    );
    if (left == null) return;
    setState(() {
      _reorder.rowLeft = left;
      _reorder.to = _reorder.targetIndex(count);
    });
  }

  void _endLongPress() {
    // Cancelled before it started (another gesture won): nothing of its own
    // to end.
    if (_trimGesture.fromLongPress) {
      _trimGesture.fromLongPress = false;
      _endTrimGesture();
      return;
    }
    if (_audioMove.active) {
      _endAudioMove(drop: true);
      return;
    }
    if (_overlayMove.active) {
      _endOverlayMove(drop: true);
      return;
    }
    _endReorder();
  }

  /// A cancelled long press drops an audio where it was; clips keep the
  /// reorder behaviour.
  void _cancelLongPress() {
    if (_audioMove.active) {
      _endAudioMove();
      return;
    }
    if (_overlayMove.active) {
      _endOverlayMove();
      return;
    }
    _endLongPress();
  }

  // Moving an audio

  /// Holding an audio lifts it: it follows the finger along the audio row,
  /// where it would land shown by an outline, until it is dropped.
  void _beginAudioMove(Offset local) {
    final project = _layout.project;
    final x = _scroll.timelineX(local);
    final fingerUs = (x / _layout.pxPerUs).round();
    final location = x < 0 ? null : project.locateAudio(fingerUs);
    if (location == null) return;
    final audio = project.audios[location.clipIndex];
    _scroll.stopFling();
    _scroll.stopFollow();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
    setState(() {
      _audioMove.begin(
        id: audio.id,
        durationUs: audio.durationUs,
        pieceStartUs: audio.timelineStartUs,
        fingerUs: fingerUs,
        fingerX: local.dx,
      );
    });
    _reorderScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => _scrollAudioRow(),
    );
  }

  /// With the finger near an edge, scrolls the timeline so far places come
  /// into reach; the piece keeps following the finger.
  void _scrollAudioRow() {
    if (!_audioMove.active) return;
    final delta = ReorderGesture.edgeScrollDelta(
      _audioMove.fingerX,
      _scroll.viewportWidth,
    );
    if (delta == 0) return;
    _scroll.setScroll(_scroll.scrollPx.value - delta, scrub: false);
    _updateAudioMove();
  }

  /// Places the held piece under the finger (snapped) and works out where
  /// it would land.
  void _updateAudioMove() {
    final id = _audioMove.audioId;
    if (id == null) return;
    final project = _layout.project;
    final pxPerUs = _layout.pxPerUs;
    final fingerUs =
        (_scroll.timelineX(Offset(_audioMove.fingerX, 0)) / pxPerUs).round();
    // Edges worth snapping to: the playhead, the video's cuts, other audios.
    final points = <int>[
      (_scroll.scrollPx.value / pxPerUs).round(),
      0,
      for (var i = 0; i < project.clips.length; i++)
        project.clipStartUs(i) + project.clips[i].durationUs,
      for (final other in project.audios)
        if (other.id != id) ...[
          other.timelineStartUs,
          other.timelineStartUs + other.durationUs,
        ],
    ];
    final start = AudioMoveGesture.startAt(
      fingerUs: fingerUs,
      grabUs: _audioMove.grabUs,
      durationUs: _audioMove.durationUs,
      snapPointsUs: points,
      radiusUs: (TimelineMetrics.audioSnapPx / pxPerUs).round(),
    );
    final landed = project.moveAudio(id, start);
    final landing = landed.audios.where((a) => a.id == id).firstOrNull;
    setState(() {
      _audioMove.startUs = start;
      _audioMove.landingUs = landing?.timelineStartUs ?? start;
    });
  }

  /// Ends the move: dropped, the piece goes where the outline was; otherwise
  /// it stays where it was.
  void _endAudioMove({bool drop = false}) {
    final id = _audioMove.audioId;
    if (id == null) return;
    _reorderScroll?.cancel();
    _reorderScroll = null;
    final startUs = _audioMove.startUs;
    setState(() => _audioMove.audioId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (drop) ref.read(editorProvider.notifier).moveAudio(id, startUs);
  }

  // Moving an overlay

  /// Holding an overlay lifts it: it follows the finger along the time axis
  /// in its own lane. Overlays may overlap, so nothing is pushed aside.
  void _beginOverlayMove(Offset local) {
    final cell = _layout.overlayLaneAt(local.dy);
    final x = _scroll.timelineX(local);
    final fingerUs = (x / _layout.pxPerUs).round();
    final index = x < 0 || cell == null
        ? -1
        : _layout.overlayIndexAt(cell.images, cell.lane, fingerUs);
    if (index < 0) return;
    final overlay = _layout.project.overlays[index];
    _scroll.stopFling();
    _scroll.stopFollow();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
    setState(() {
      _overlayMove.begin(
        id: overlay.id,
        durationUs: overlay.durationUs,
        pieceStartUs: overlay.startUs,
        fingerUs: fingerUs,
        fingerX: local.dx,
      );
    });
    _reorderScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => _scrollOverlayRow(),
    );
  }

  void _scrollOverlayRow() {
    if (!_overlayMove.active) return;
    final delta = ReorderGesture.edgeScrollDelta(
      _overlayMove.fingerX,
      _scroll.viewportWidth,
    );
    if (delta == 0) return;
    _scroll.setScroll(_scroll.scrollPx.value - delta, scrub: false);
    _updateOverlayMove();
  }

  /// Places the held overlay under the finger, snapped to the playhead, the
  /// video's ends and the edges of other overlays.
  void _updateOverlayMove() {
    final id = _overlayMove.audioId;
    if (id == null) return;
    final project = _layout.project;
    final pxPerUs = _layout.pxPerUs;
    final fingerUs =
        (_scroll.timelineX(Offset(_overlayMove.fingerX, 0)) / pxPerUs).round();
    final points = <int>[
      (_scroll.scrollPx.value / pxPerUs).round(),
      0,
      project.durationUs,
      for (final other in project.overlays)
        if (other.id != id) ...[other.startUs, other.endUs],
    ];
    final start = AudioMoveGesture.startAt(
      fingerUs: fingerUs,
      grabUs: _overlayMove.grabUs,
      durationUs: _overlayMove.durationUs,
      snapPointsUs: points,
      radiusUs: (TimelineMetrics.audioSnapPx / pxPerUs).round(),
    );
    // Never past the point where the video has ended.
    final latest = math.max(0, project.durationUs - minOverlayDurationUs);
    setState(() => _overlayMove.startUs = math.min(start, latest));
  }

  /// Ends the move: dropped, the overlay starts where it was drawn.
  void _endOverlayMove({bool drop = false}) {
    final id = _overlayMove.audioId;
    if (id == null) return;
    _reorderScroll?.cancel();
    _reorderScroll = null;
    final startUs = _overlayMove.startUs;
    setState(() => _overlayMove.audioId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (drop) ref.read(editorProvider.notifier).moveOverlay(id, startUs);
  }

  /// Drops the held clip without moving it.
  void _cancelReorder() {
    if (!mounted || !_reorder.active) return;
    _reorder.to = _reorder.from;
    _endReorder();
  }

  void _endReorder() {
    final clipId = _reorder.clipId;
    if (clipId == null) return;
    _reorderScroll?.cancel();
    _reorderScroll = null;
    final to = _reorder.to;
    setState(() => _reorder.clipId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (to != _reorder.from) {
      ref.read(editorProvider.notifier).moveClip(clipId, to);
    }
  }

  /// The clips as squares in a row, the held one under the finger and the
  /// others making room where it would go.
  Widget _buildReorder(int shortEdgePx) {
    final project = _layout.project;
    final clips = project.clips;
    final from = clips.indexWhere((c) => c.id == _reorder.clipId);
    if (from < 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _cancelReorder());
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

  // Tap and trim

  void _onTapUp(TapUpDetails details) {
    final notifier = ref.read(editorProvider.notifier);
    final x = _scroll.timelineX(details.localPosition);
    final y = details.localPosition.dy;
    final project = _layout.project;
    final cell = _layout.overlayLaneAt(y);
    if (cell != null) {
      final index = x < 0
          ? -1
          : _layout.overlayIndexAt(
              cell.images,
              cell.lane,
              (x / _layout.pxPerUs).round(),
            );
      final emptyRow =
          (cell.images ? _layout.imageLaneCount : _layout.textLaneCount) == 0;
      if (index >= 0) {
        notifier.toggleSelection(project.overlays[index].id);
      } else if (emptyRow && _onPlaceholder(x)) {
        // The empty row is its own add button.
        if (cell.images) {
          addImageOverlay(context, ref);
        } else {
          addTextOverlay(context, ref);
        }
      } else if (_selectedClipId != null) {
        notifier.toggleSelection(null);
      }
      return;
    }
    final onStrip =
        y >= TimelineMetrics.stripTop &&
        y <= TimelineMetrics.stripTop + TimelineMetrics.stripHeight;
    final onAudios = _layout.onAudioRow(y);
    final track = onStrip
        ? project.clips
        : onAudios
        ? project.audios
        : const <domain.Clip>[];
    final positionUs = (x / _layout.pxPerUs).round();
    final location = x < 0 || (onStrip && x >= _layout.totalWidthPx)
        ? null
        : onStrip
        ? project.locate(positionUs)
        : onAudios
        ? project.locateAudio(positionUs)
        : null;
    if (location == null) {
      if (onAudios && project.audios.isEmpty && _onPlaceholder(x)) {
        addAudio(context, ref);
      } else if (_selectedClipId != null) {
        notifier.toggleSelection(null);
      }
      return;
    }
    notifier.toggleSelection(track[location.clipIndex].id);
  }

  /// Whether timeline x [x] is over the stretched empty-row placeholders.
  bool _onPlaceholder(double x) =>
      !_trimming && x >= 0 && x <= _layout.scrollWidthPx;

  /// The handle of the selected clip under [local], if any.
  TrimEdge? _handleAt(Offset local) => TrimGesture.handleAt(
    project: _layout.project,
    selectedClipId: _selectedClipId,
    pxPerUs: _layout.pxPerUs,
    localY: local.dy,
    timelineX: _scroll.timelineX(local),
  );

  void _onScaleStart(ScaleStartDetails details) {
    // While a clip is held, other fingers neither pinch nor scroll.
    if (_holding) return;
    _scroll.beginScale();
    if (details.pointerCount >= 2) {
      _scroll.beginGesture(TimelineGesture.pinch);
      return;
    }
    final edge = _handleAt(details.localFocalPoint);
    if (edge != null && _scroll.gesture == TimelineGesture.none) {
      _beginTrim(edge, details.localFocalPoint.dx);
      return;
    }
    _scroll.beginGesture(TimelineGesture.scroll);
  }

  void _beginTrim(TrimEdge edge, double focalX) {
    _scroll.gesture = TimelineGesture.trim;
    _scroll.stopFollow();
    final clipId = _selectedClipId!;
    final project = _layout.project;
    final overlay = project.findOverlay(clipId);
    final clip = overlay == null ? project.findClip(clipId) : null;
    if (overlay == null && clip == null) {
      _scroll.gesture = TimelineGesture.none;
      return;
    }
    // Overlays are trimmed in timeline time, clips in source time.
    _trimGesture.begin(
      focalX: focalX,
      baseEdgeUs: overlay != null
          ? (edge == TrimEdge.start ? overlay.startUs : overlay.endUs)
          : (edge == TrimEdge.start ? clip!.startUs : clip!.endUs),
      speed: clip?.averageSpeed ?? 1,
    );
    ref.read(editorProvider.notifier).beginTrim(clipId, edge);
  }

  void _endTrimGesture() {
    _scroll.gesture = TimelineGesture.none;
    // The playback controller moves the playhead to the edited edge.
    ref.read(editorProvider.notifier).endTrim();
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_holding) return;
    switch (_scroll.gesture) {
      case TimelineGesture.trim:
        _updateTrim(details.localFocalPoint.dx);
      case TimelineGesture.pinch:
        _updatePinch(details.scale);
      case TimelineGesture.scroll:
        if (details.pointerCount >= 2) {
          _scroll.gesture = TimelineGesture.pinch;
          _updatePinch(details.scale);
        } else {
          _scroll.setScroll(
            _scroll.scrollPx.value - details.focalPointDelta.dx,
            scrub: true,
          );
        }
      case TimelineGesture.none:
        break;
    }
  }

  void _updateTrim(double focalX) {
    if (ref.read(editorProvider).trim == null) return;
    // Clips keep their positions during the drag, so the handle simply
    // follows the finger.
    ref
        .read(editorProvider.notifier)
        .updateTrim(_trimGesture.edgeUsAt(focalX, _layout.pxPerUs));
  }

  void _updatePinch(double scale) {
    setState(() => _scroll.updatePinch(scale));
  }

  void _onScaleEnd(ScaleEndDetails details) {
    // Lifting one finger of a pinch restarts the gesture with the other one.
    if (details.pointerCount > 0) return;
    if (_scroll.gesture == TimelineGesture.trim) {
      _endTrimGesture();
      return;
    }
    _scroll.endScale(-details.velocity.pixelsPerSecond.dx);
  }
}
