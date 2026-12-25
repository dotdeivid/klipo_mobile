import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/project.dart';
import '../../domain/clip.dart' as domain;
import '../../domain/project_edits.dart';
import '../editor_actions.dart';
import 'audio_waveform.dart';
import 'thumbnail_tile.dart';
import 'timeline_layout.dart';

enum _Gesture { none, scroll, pinch, trim }

/// Thumbnail strip under a fixed, centered playhead, with a time ruler on
/// top, a button to mute every video before the first clip and one to add
/// videos after the last. Below it, the audio row: audios back to back from
/// the start, dimmed past the video's end, where they are cut.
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
  static const _rulerHeight = 20.0;
  static const _stripHeight = 56.0;
  static const _stripTop = _rulerHeight + 8;
  static const _audioHeight = 40.0;
  static const _audioTop = _stripTop + _stripHeight + 8;
  static const _height = _audioTop + _audioHeight + 8;
  static const _addButtonGapPx = 10.0;
  static const _muteButtonSizePx = 36.0;
  static const _muteButtonGapPx = 12.0;
  static const _clipGapPx = 1.0;
  static const _handleWidthPx = 14.0;
  static const _handleHitSlopPx = 18.0;
  static const _defaultPxPerSecond = 56.0;
  static const _maxPxPerSecond = 600.0;
  static const _minFlingVelocity = 50.0;

  /// Longest extrapolation without a new native report.
  static const _maxExtrapolationUs = 100000;

  /// Small backward corrections during playback are held, not drawn.
  static const _maxHeldRegressionUs = 250000;

  /// Timeline x (logical px from the start) that sits under the playhead.
  final _scrollPx = ValueNotifier<double>(0);

  /// Index of the half-viewport the playhead is in; drives tile rebuilds.
  final _window = ValueNotifier<int>(0);

  late final AnimationController _fling = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onFlingTick);
  late final Ticker _follow = createTicker((_) => _onFollowTick());
  final _sinceReport = Stopwatch();

  double _viewportWidth = 0;
  double? _pxPerSecond;
  double _minPxPerSecond = 1;
  late TimelineLayout _layout;
  Project? _laidOutProject;
  String? _selectedClipId;
  bool _videoMuted = false;
  bool _trimming = false;

  _Gesture _gesture = _Gesture.none;
  bool _flinging = false;
  double _pinchStartPxPerSecond = 0;

  // Trim drag.
  double _trimStartFocalX = 0;
  int _trimBaseEdgeUs = 0;
  double _trimSpeed = 1;

  // Reorder drag: the clip held, where it was and where it would go.
  String? _reorderId;
  int _reorderFrom = 0;
  int _reorderTo = 0;
  double _reorderFingerX = 0;

  /// Viewport x of the first square.
  double _reorderRowLeft = 0;

  /// False on the first frame, when the squares still have the clips'
  /// sizes, so they shrink into place.
  bool _reorderSettled = false;
  Timer? _reorderScroll;

  /// Whether the running trim started from a long press on a handle.
  bool _longPressTrim = false;

  int _reportedPositionUs = 0;

  /// Whether the last native report moved forward. Right after play the
  /// player holds its position while audio starts; extrapolating then would
  /// run ahead and snap back on the next report.
  bool _advancing = false;

  double get _halfViewport => _viewportWidth / 2;

  bool get _interacting => _gesture != _Gesture.none || _flinging;

  @override
  void dispose() {
    _reorderScroll?.cancel();
    _fling.dispose();
    _follow.dispose();
    _scrollPx.dispose();
    _window.dispose();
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
        if (!_follow.isActive) _follow.start();
      } else {
        _follow.stop();
        _moveToReportedPosition();
      }
    });
    ref.listen(playbackPositionProvider, (_, positionUs) {
      _advancing = positionUs > _reportedPositionUs;
      _reportedPositionUs = positionUs;
      _sinceReport.reset();
      _sinceReport.start();
      if (!_follow.isActive) _moveToReportedPosition();
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportWidth = constraints.maxWidth;
        // Zoom limits stay fixed while a trim changes the duration.
        if (_gesture != _Gesture.trim) _updateZoomLimits(project.timelineEndUs);
        _layout = TimelineLayout(
          project: project,
          pxPerSecond: _pxPerSecond!,
          tileExtentPx: _stripHeight,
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
          160,
          (_stripHeight * math.sqrt2 * MediaQuery.devicePixelRatioOf(context))
              .ceil(),
        );

        return SizedBox(
          height: _height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _onTapUp,
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            onLongPressStart: _onLongPressStart,
            onLongPressMoveUpdate: _onLongPressMoveUpdate,
            onLongPressEnd: (_) => _endLongPress(),
            onLongPressCancel: _endLongPress,
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _scrollPx,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(_halfViewport - _scrollPx.value, 0),
                        child: child,
                      ),
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<int>(
                          valueListenable: _window,
                          builder: (context, window, _) =>
                              _buildTiles(window, shortEdgePx),
                        ),
                      ),
                    ),
                  ),
                  // Outside the moving layer so they stay tappable wherever
                  // the strip is.
                  if (_reorderId == null)
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _scrollPx,
                        builder: (context, _) => _buildStripButtons(),
                      ),
                    ),
                  if (_reorderId != null)
                    Positioned.fill(child: _buildReorder(shortEdgePx)),
                  const Center(child: _Playhead(height: _height)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTiles(int window, int shortEdgePx) {
    // Half a viewport of margin on each side of what is visible.
    final fromPx = (window - 2) * _halfViewport;
    final toPx = (window + 3) * _halfViewport;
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
            height: _rulerHeight,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _RulerPainter(
                  fromPx: rulerFromPx,
                  pxPerSecond: _layout.pxPerSecond,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        // While reordering, the clips are drawn as squares instead.
        for (final span
            in _reorderId == null
                ? _layout.visibleClips(fromPx, toPx)
                : const <ClipSpan>[])
          _spanBox(
            span,
            top: _stripTop,
            height: _stripHeight,
            content: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final tile in span.tiles)
                    Positioned(
                      key: ValueKey(tile.slot),
                      left: tile.leftPx - _clipGapPx,
                      top: 0,
                      bottom: 0,
                      // Slight overlap hides seams between tiles.
                      width: tile.widthPx + 0.5,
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
        for (final span in _layout.visibleAudios(fromPx, toPx))
          _spanBox(
            span,
            top: _audioTop,
            height: _audioHeight,
            content: _AudioBar(
              name: span.clip.name ?? 'Audio',
              inset: span.clip.id == _selectedClipId ? _handleWidthPx + 4 : 8,
              waveform: AudioWaveform(
                uri: span.clip.sourceUri,
                fromUs: span.fromUs,
                pxPerUs: _layout.pxPerUs,
                visibleFromPx: fromPx - span.leftPx,
                visibleToPx: toPx - span.leftPx,
                color: Theme.of(context).colorScheme.onTertiaryContainer
                    .withValues(alpha: 0.35),
              ),
            ),
            // Past the video's end the audio is not played.
            cutFromPx: _layout.totalWidthPx - span.leftPx,
          ),
      ],
    );
  }

  /// A clip or audio with its [content], trim shades, badges and, when
  /// selected, its frame and handles. Everything from [cutFromPx] (relative
  /// to the span) on is dimmed.
  Widget _spanBox(
    ClipSpan span, {
    required double top,
    required double height,
    required Widget content,
    double? cutFromPx,
  }) {
    return Positioned(
      key: ValueKey(span.clip.id),
      left: span.leftPx + _clipGapPx,
      top: top,
      width: math.max(0, span.widthPx - 2 * _clipGapPx),
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: content),
          if (span.clip.fadeInUs > 0 || span.clip.fadeOutUs > 0)
            Positioned(
              left: span.activeLeftPx,
              width: span.activeRightPx - span.activeLeftPx,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _FadePainter(
                    fadeInPx: span.clip.fadeInUs * _layout.pxPerUs,
                    fadeOutPx: span.clip.fadeOutUs * _layout.pxPerUs,
                  ),
                ),
              ),
            ),
          if (cutFromPx != null && cutFromPx < span.widthPx)
            Positioned(
              left: math.max(0, cutFromPx),
              top: 0,
              bottom: 0,
              right: 0,
              child: const _CutShade(),
            ),
          if (span.activeLeftPx > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: span.activeLeftPx,
              child: const _TrimmedShade(),
            ),
          if (span.activeRightPx < span.widthPx)
            Positioned(
              left: span.activeRightPx,
              top: 0,
              bottom: 0,
              right: 0,
              child: const _TrimmedShade(),
            ),
          if (span.clip.volume != 1)
            Positioned(
              right:
                  span.widthPx -
                  span.activeRightPx +
                  (span.clip.id == _selectedClipId ? _handleWidthPx + 4 : 4),
              bottom: 4,
              child: _VolumeBadge(span.clip),
            ),
          if (span.clip.speed != 1)
            Positioned(
              left:
                  span.activeLeftPx +
                  (span.clip.id == _selectedClipId ? _handleWidthPx + 4 : 4),
              bottom: 4,
              child: _Badge(child: Text(formatSpeed(span.clip.speed))),
            ),
          if (span.clip.id == _selectedClipId) ...[
            Positioned(
              left: span.activeLeftPx,
              width: span.activeRightPx - span.activeLeftPx,
              top: 0,
              bottom: 0,
              child: const _SelectionFrame(),
            ),
            Positioned(
              left: span.activeLeftPx,
              top: 0,
              bottom: 0,
              width: _handleWidthPx,
              child: const _TrimHandle(edge: TrimEdge.start),
            ),
            Positioned(
              left: span.activeRightPx - _handleWidthPx,
              top: 0,
              bottom: 0,
              width: _handleWidthPx,
              child: const _TrimHandle(edge: TrimEdge.end),
            ),
            Positioned(
              right: span.widthPx - span.activeRightPx + _handleWidthPx + 4,
              top: 4,
              child: _DurationBadge(span.clip.durationUs),
            ),
          ],
        ],
      ),
    );
  }

  /// The mute button before the first clip, the add buttons after the last
  /// clip and audio, placed where the strip currently is.
  Widget _buildStripButtons() {
    final stripLeftPx = _halfViewport - _scrollPx.value;
    final noAudios = _layout.project.audios.isEmpty;
    return Stack(
      children: [
        Positioned(
          left: stripLeftPx - _muteButtonGapPx - _muteButtonSizePx,
          top: _stripTop + (_stripHeight - _muteButtonSizePx) / 2,
          width: _muteButtonSizePx,
          height: _muteButtonSizePx,
          child: _VideoMuteButton(
            muted: _videoMuted,
            onPressed: _trimming
                ? null
                : ref.read(editorProvider.notifier).toggleVideoMuted,
          ),
        ),
        Positioned(
          left: stripLeftPx + _layout.totalWidthPx + _addButtonGapPx,
          top: _stripTop,
          width: _stripHeight * 0.8,
          height: _stripHeight,
          child: _AddButton(onPressed: () => addVideos(context, ref)),
        ),
        Positioned(
          left: stripLeftPx + (noAudios ? 0 : _layout.audiosWidthPx + 10),
          top: _audioTop,
          height: _audioHeight,
          child: noAudios
              ? _AddAudioButton(
                  onPressed: _trimming ? null : () => addAudio(context, ref),
                )
              : SizedBox(
                  width: _audioHeight,
                  child: _AddButton(onPressed: () => addAudio(context, ref)),
                ),
        ),
      ],
    );
  }

  void _updateZoomLimits(int durationUs) {
    final durationSeconds = math.max(durationUs / 1e6, 0.1);
    // At the minimum zoom the whole project fits in most of the viewport.
    _minPxPerSecond = math.min(
      _viewportWidth * 0.8 / durationSeconds,
      _defaultPxPerSecond,
    );
    _pxPerSecond = (_pxPerSecond ?? _defaultPxPerSecond).clamp(
      _minPxPerSecond,
      _maxPxPerSecond,
    );
  }

  // Scrolling

  void _setScroll(double px, {required bool scrub}) {
    final value = px.clamp(0.0, _layout.scrollWidthPx);
    _scrollPx.value = value;
    if (_halfViewport > 0) _window.value = (value / _halfViewport).floor();
    if (scrub) {
      ref
          .read(playbackProvider.notifier)
          .scrubTo((value / _layout.pxPerUs).round());
    }
  }

  void _moveToReportedPosition() {
    if (!mounted || _interacting || _follow.isActive) return;
    final int positionUs = ref.read(playbackPositionProvider);
    _setScroll(positionUs * _layout.pxPerUs, scrub: false);
  }

  /// Extrapolates between native position reports for a smooth follow,
  /// never moving backwards by less than [_maxHeldRegressionUs].
  void _onFollowTick() {
    if (_interacting) return;
    final extrapolatedUs = _advancing
        ? math.min(_sinceReport.elapsedMicroseconds, _maxExtrapolationUs)
        : 0;
    final estimatedUs = _reportedPositionUs + extrapolatedUs;
    final displayedUs = _scrollPx.value / _layout.pxPerUs;
    final regressionUs = displayedUs - estimatedUs;
    if (regressionUs > 0 && regressionUs < _maxHeldRegressionUs) return;
    _setScroll(estimatedUs * _layout.pxPerUs, scrub: false);
  }

  /// Converts a point of this widget to a timeline x.
  double _timelineX(Offset local) => _scrollPx.value - _halfViewport + local.dx;

  // Gestures

  // Reordering

  static const _reorderGapPx = 6.0;
  static const _reorderEdgePx = 48.0;
  static const _reorderScrollPxPerTick = 10.0;

  double get _squareStepPx => _stripHeight + _reorderGapPx;

  /// Holding a video clip lifts it: every clip shrinks to a square and the
  /// held one follows the finger until it is dropped.
  void _onLongPressStart(LongPressStartDetails details) {
    final project = _layout.project;
    final y = details.localPosition.dy;
    if (_trimming || _gesture != _Gesture.none) return;
    // A finger resting on a trim handle wins over the trim's own gesture
    // after a while; it keeps trimming instead of moving the clip.
    final edge = _handleAt(details.localPosition);
    if (edge != null) {
      _longPressTrim = true;
      _beginTrim(edge, details.localPosition.dx);
      return;
    }
    if (project.clips.length < 2 ||
        y < _stripTop ||
        y > _stripTop + _stripHeight) {
      return;
    }
    final x = _timelineX(details.localPosition);
    if (x < 0 || x >= _layout.totalWidthPx) return;
    final location = project.locate((x / _layout.pxPerUs).round());
    if (location == null) return;
    _stopFling();
    _follow.stop();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
    final fingerX = details.localPosition.dx;
    setState(() {
      _reorderId = project.clips[location.clipIndex].id;
      _reorderFrom = location.clipIndex;
      _reorderTo = location.clipIndex;
      _reorderFingerX = fingerX;
      // The held clip's square starts under the finger.
      _reorderRowLeft =
          fingerX - location.clipIndex * _squareStepPx - _stripHeight / 2;
      _reorderSettled = false;
    });
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reorderId != null) {
        setState(() => _reorderSettled = true);
      }
    });
    _reorderScroll = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _scrollReorderRow(),
    );
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (_longPressTrim) {
      _updateTrim(details.localPosition.dx);
      return;
    }
    if (_reorderId == null) return;
    setState(() {
      _reorderFingerX = details.localPosition.dx;
      _reorderTo = _reorderTarget();
    });
  }

  /// With the finger near an edge, moves the row the other way so far
  /// clips come into reach.
  void _scrollReorderRow() {
    if (_reorderId == null) return;
    final count = _layout.project.clips.length;
    final rowWidthPx = count * _squareStepPx - _reorderGapPx;
    double delta = 0;
    if (_reorderFingerX < _reorderEdgePx) {
      delta = _reorderScrollPxPerTick;
    } else if (_reorderFingerX > _viewportWidth - _reorderEdgePx) {
      delta = -_reorderScrollPxPerTick;
    }
    if (delta == 0) return;
    // Keep the row's ends reachable, never scrolled past them.
    final minLeft = math.min(
      _reorderEdgePx,
      _viewportWidth - _reorderEdgePx - rowWidthPx,
    );
    final left = (_reorderRowLeft + delta).clamp(minLeft, _reorderEdgePx);
    if (left == _reorderRowLeft) return;
    setState(() {
      _reorderRowLeft = left;
      _reorderTo = _reorderTarget();
    });
  }

  /// Index the held clip would take if dropped now.
  int _reorderTarget() {
    final count = _layout.project.clips.length;
    final slot =
        (_reorderFingerX - _reorderRowLeft - _stripHeight / 2) / _squareStepPx;
    return slot.round().clamp(0, count - 1);
  }

  void _endLongPress() {
    // Cancelled before it started (another gesture won): nothing of its own
    // to end.
    if (_longPressTrim) {
      _longPressTrim = false;
      _endTrimGesture();
      return;
    }
    _endReorder();
  }

  /// Drops the held clip without moving it.
  void _cancelReorder() {
    if (!mounted || _reorderId == null) return;
    _reorderTo = _reorderFrom;
    _endReorder();
  }

  void _endReorder() {
    final clipId = _reorderId;
    if (clipId == null) return;
    _reorderScroll?.cancel();
    _reorderScroll = null;
    final to = _reorderTo;
    setState(() => _reorderId = null);
    ref.read(reorderingProvider.notifier).set(false);
    if (to != _reorderFrom) {
      ref.read(editorProvider.notifier).moveClip(clipId, to);
    }
  }

  /// The clips as squares in a row, the held one under the finger and the
  /// others making room where it would go.
  Widget _buildReorder(int shortEdgePx) {
    final project = _layout.project;
    final clips = project.clips;
    final from = clips.indexWhere((c) => c.id == _reorderId);
    if (from < 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _cancelReorder());
      return const SizedBox.shrink();
    }
    _reorderFrom = from;
    final stripLeftPx = _halfViewport - _scrollPx.value;
    final squares = <Widget>[];
    var rest = 0;
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (clip.id == _reorderId) continue;
      final slot = rest < _reorderTo ? rest : rest + 1;
      rest++;
      squares.add(
        AnimatedPositioned(
          key: ValueKey(clip.id),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          left: _reorderSettled
              ? _reorderRowLeft + slot * _squareStepPx
              : stripLeftPx + project.clipStartUs(i) * _layout.pxPerUs,
          top: _stripTop,
          width: _reorderSettled
              ? _stripHeight
              : clip.durationUs * _layout.pxPerUs - 2 * _clipGapPx,
          height: _stripHeight,
          child: _ReorderSquare(clip: clip, shortEdgePx: shortEdgePx),
        ),
      );
    }
    // The held clip by id: the strip may have changed since it was picked.
    final held = clips.firstWhere((c) => c.id == _reorderId);
    squares.add(
      AnimatedPositioned(
        key: ValueKey(held.id),
        // Follows the finger at once; only the first shrink is animated.
        duration: _reorderSettled
            ? Duration.zero
            : const Duration(milliseconds: 180),
        left: _reorderSettled
            ? _reorderFingerX - _stripHeight / 2
            : stripLeftPx + project.clipStartUs(_reorderFrom) * _layout.pxPerUs,
        top: _stripTop - 6,
        width: _reorderSettled
            ? _stripHeight
            : held.durationUs * _layout.pxPerUs - 2 * _clipGapPx,
        height: _stripHeight,
        child: _ReorderSquare(clip: held, shortEdgePx: shortEdgePx, held: true),
      ),
    );
    return Stack(clipBehavior: Clip.none, children: squares);
  }

  void _onTapUp(TapUpDetails details) {
    final notifier = ref.read(editorProvider.notifier);
    final x = _timelineX(details.localPosition);
    final y = details.localPosition.dy;
    final project = _layout.project;
    final onStrip = y >= _stripTop && y <= _stripTop + _stripHeight;
    final onAudios = y >= _audioTop && y <= _audioTop + _audioHeight;
    final track = onStrip
        ? project.clips
        : onAudios
        ? project.audios
        : const <domain.Clip>[];
    final trackWidthPx = onStrip ? _layout.totalWidthPx : _layout.audiosWidthPx;
    final location = x < 0 || x >= trackWidthPx
        ? null
        : locateIn(track, (x / _layout.pxPerUs).round());
    if (location == null) {
      if (_selectedClipId != null) notifier.toggleSelection(null);
      return;
    }
    notifier.toggleSelection(track[location.clipIndex].id);
  }

  /// The handle of the selected clip under [local], if any.
  TrimEdge? _handleAt(Offset local) {
    final clipId = _selectedClipId;
    if (clipId == null) return null;
    final project = _layout.project;
    final clip = project.findClip(clipId);
    if (clip == null) return null;
    final audioIndex = project.indexOfAudio(clipId);
    final audio = audioIndex >= 0;
    final top = audio ? _audioTop : _stripTop;
    final height = audio ? _audioHeight : _stripHeight;
    // The rows are close: vertically, the slop must not reach the other row.
    const rowSlopPx = 6.0;
    final y = local.dy;
    if (y < top - rowSlopPx || y > top + height + rowSlopPx) return null;
    final startUs = audio
        ? project.audioStartUs(audioIndex)
        : project.clipStartUs(project.indexOfClip(clipId));
    final leftPx = startUs * _layout.pxPerUs;
    final rightPx = leftPx + clip.durationUs * _layout.pxPerUs;
    final x = _timelineX(local);
    const center = _handleWidthPx / 2;
    final toStart = (x - (leftPx + center)).abs();
    final toEnd = (x - (rightPx - center)).abs();
    if (math.min(toStart, toEnd) > center + _handleHitSlopPx) return null;
    return toStart <= toEnd ? TrimEdge.start : TrimEdge.end;
  }

  void _onScaleStart(ScaleStartDetails details) {
    // While a clip is held, other fingers neither pinch nor scroll.
    if (_reorderId != null) return;
    _stopFling();
    _pinchStartPxPerSecond = _pxPerSecond!;
    if (details.pointerCount >= 2) {
      _beginGesture(_Gesture.pinch);
      return;
    }
    final edge = _handleAt(details.localFocalPoint);
    if (edge != null && _gesture == _Gesture.none) {
      _beginTrim(edge, details.localFocalPoint.dx);
      return;
    }
    _beginGesture(_Gesture.scroll);
  }

  void _beginTrim(TrimEdge edge, double focalX) {
    _gesture = _Gesture.trim;
    _follow.stop();
    final clipId = _selectedClipId!;
    final clip = _layout.project.findClip(clipId)!;
    _trimStartFocalX = focalX;
    _trimBaseEdgeUs = edge == TrimEdge.start ? clip.startUs : clip.endUs;
    _trimSpeed = clip.speed;
    ref.read(editorProvider.notifier).beginTrim(clipId, edge);
  }

  void _endTrimGesture() {
    _gesture = _Gesture.none;
    // The playback controller moves the playhead to the edited edge.
    ref.read(editorProvider.notifier).endTrim();
  }

  /// Enters scroll or pinch, starting a scrub if none is running.
  void _beginGesture(_Gesture gesture) {
    if (_gesture == _Gesture.trim) return;
    final wasInteracting = _interacting;
    _gesture = gesture;
    if (!wasInteracting) {
      _follow.stop();
      ref.read(playbackProvider.notifier).beginScrub();
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_reorderId != null) return;
    switch (_gesture) {
      case _Gesture.trim:
        _updateTrim(details.localFocalPoint.dx);
      case _Gesture.pinch:
        _updatePinch(details.scale);
      case _Gesture.scroll:
        if (details.pointerCount >= 2) {
          _gesture = _Gesture.pinch;
          _updatePinch(details.scale);
        } else {
          _setScroll(_scrollPx.value - details.focalPointDelta.dx, scrub: true);
        }
      case _Gesture.none:
        break;
    }
  }

  void _updateTrim(double focalX) {
    if (ref.read(editorProvider).trim == null) return;
    final pxPerUs = _layout.pxPerUs;
    // The edge is in source time, which passes faster on a faster clip.
    final dxUs = ((focalX - _trimStartFocalX) / pxPerUs * _trimSpeed).round();
    // Clips keep their positions during the drag, so the handle simply
    // follows the finger.
    ref.read(editorProvider.notifier).updateTrim(_trimBaseEdgeUs + dxUs);
  }

  void _updatePinch(double scale) {
    // Keep the frame under the playhead while zooming.
    final positionUs = _scrollPx.value / _layout.pxPerUs;
    setState(() {
      _pxPerSecond = (_pinchStartPxPerSecond * scale).clamp(
        _minPxPerSecond,
        _maxPxPerSecond,
      );
      _layout = TimelineLayout(
        project: _layout.project,
        pxPerSecond: _pxPerSecond!,
        tileExtentPx: _stripHeight,
      );
      _setScroll(positionUs * _layout.pxPerUs, scrub: false);
    });
  }

  void _onScaleEnd(ScaleEndDetails details) {
    // Lifting one finger of a pinch restarts the gesture with the other one.
    if (details.pointerCount > 0) return;
    final gesture = _gesture;
    if (gesture == _Gesture.trim) {
      _endTrimGesture();
      return;
    }
    _gesture = _Gesture.none;
    final velocity = -details.velocity.pixelsPerSecond.dx;
    if (gesture == _Gesture.scroll && velocity.abs() >= _minFlingVelocity) {
      _flinging = true;
      _fling.animateWith(
        ClampingScrollSimulation(position: _scrollPx.value, velocity: velocity),
      );
      _fling.addStatusListener(_onFlingStatus);
    } else {
      _endScrub();
    }
  }

  void _onFlingTick() {
    final atBound = _fling.value <= 0 || _fling.value >= _layout.scrollWidthPx;
    _setScroll(_fling.value, scrub: true);
    if (atBound) {
      _stopFling();
      _endScrub();
    }
  }

  void _onFlingStatus(AnimationStatus status) {
    if (status.isAnimating) return;
    _fling.removeStatusListener(_onFlingStatus);
    _flinging = false;
    _endScrub();
  }

  /// Stops a fling; the scrub it belongs to continues with the new gesture.
  void _stopFling() {
    _fling.removeStatusListener(_onFlingStatus);
    _fling.stop();
    _flinging = false;
  }

  void _endScrub() {
    if (_interacting) return;
    ref.read(playbackProvider.notifier).endScrub();
  }
}

class _Playhead extends StatelessWidget {
  const _Playhead({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 2,
        height: height,
        decoration: BoxDecoration(
          color: _ink(context),
          borderRadius: BorderRadius.circular(1),
          boxShadow: [BoxShadow(color: _inkContrast(context), blurRadius: 2)],
        ),
      ),
    );
  }
}

/// Playhead, selection frame and handles: the strongest contrast with the
/// background, dark in the light theme and light in the dark one.
Color _ink(BuildContext context) => Theme.of(context).colorScheme.onSurface;

/// Grip and glow drawn on top of [_ink].
Color _inkContrast(BuildContext context) =>
    Theme.of(context).colorScheme.surface.withValues(alpha: 0.7);

/// Length of the selected clip, over its top right corner.
class _DurationBadge extends StatelessWidget {
  const _DurationBadge(this.durationUs);

  final int durationUs;

  @override
  Widget build(BuildContext context) =>
      _Badge(child: Text(formatClipDuration(durationUs)));
}

/// The clip's own volume when it is not the original one.
class _VolumeBadge extends StatelessWidget {
  const _VolumeBadge(this.clip);

  final domain.Clip clip;

  @override
  Widget build(BuildContext context) {
    return _Badge(
      child: clip.volume == 0
          ? const Icon(Icons.volume_off, size: 13, color: Colors.white)
          : Text('${(clip.volume * 100).round()} %'),
    );
  }
}

/// Small white-on-dark label drawn over the thumbnails.
class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: DefaultTextStyle(
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Mutes or restores the sound of every video; sits before the first clip.
class _VideoMuteButton extends StatelessWidget {
  const _VideoMuteButton({required this.muted, required this.onPressed});

  final bool muted;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: muted ? 'Activar sonido de los videos' : 'Silenciar videos',
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Icon(
            muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// An audio in the audio row: its name over its waveform on a colored bar.
/// [inset] keeps the name clear of the trim handle.
class _AudioBar extends StatelessWidget {
  const _AudioBar({
    required this.name,
    required this.inset,
    required this.waveform,
  });

  final String name;
  final double inset;
  final Widget waveform;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            top: 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: waveform,
            ),
          ),
          Padding(
            padding: EdgeInsets.only(left: inset, right: 8, top: 3),
            child: Row(
              children: [
                Icon(
                  Icons.music_note,
                  size: 12,
                  color: scheme.onTertiaryContainer,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a clip's fades as dark wedges: from the bottom corner up to full
/// height where the fade in ends, and down again over the fade out.
class _FadePainter extends CustomPainter {
  const _FadePainter({required this.fadeInPx, required this.fadeOutPx});

  final double fadeInPx;
  final double fadeOutPx;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.45);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    if (fadeInPx > 0) {
      final wedge = Path()
        ..moveTo(0, 0)
        ..lineTo(fadeInPx, 0)
        ..lineTo(0, size.height)
        ..close();
      canvas
        ..drawPath(wedge, shade)
        ..drawLine(Offset(0, size.height), Offset(fadeInPx, 0), line);
    }
    if (fadeOutPx > 0) {
      final right = size.width;
      final wedge = Path()
        ..moveTo(right, 0)
        ..lineTo(right - fadeOutPx, 0)
        ..lineTo(right, size.height)
        ..close();
      canvas
        ..drawPath(wedge, shade)
        ..drawLine(
          Offset(right, size.height),
          Offset(right - fadeOutPx, 0),
          line,
        );
    }
  }

  @override
  bool shouldRepaint(_FadePainter old) =>
      old.fadeInPx != fadeInPx || old.fadeOutPx != fadeOutPx;
}

/// Fades the part of an audio that passes the video's end.
class _CutShade extends StatelessWidget {
  const _CutShade();

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
        child: ColoredBox(color: surface.withValues(alpha: 0.65)),
      ),
    );
  }
}

/// Shown in the empty audio row, where the first audio will start.
class _AddAudioButton extends StatelessWidget {
  const _AddAudioButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                'Agregar audio',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Adds videos after the last clip.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: Icon(Icons.add, color: scheme.onSurface),
      ),
    );
  }
}

/// Time marks along the strip: a labelled mark every few seconds and dots
/// between them, spaced for the current zoom. [fromPx] is the timeline x
/// of the painter's left edge.
class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.fromPx,
    required this.pxPerSecond,
    required this.color,
  });

  /// Seconds between labels; the first one that leaves enough room is used.
  static const _labelSteps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800];
  static const _minLabelSpacingPx = 72.0;
  static const _dotsPerLabel = 4;

  final double fromPx;
  final double pxPerSecond;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stepSeconds = _labelSteps.firstWhere(
      (step) => step * pxPerSecond >= _minLabelSpacingPx,
      orElse: () => _labelSteps.last,
    );
    final labelPx = stepSeconds * pxPerSecond;
    final dotPx = labelPx / (_dotsPerLabel + 1);
    final dot = Paint()..color = color.withValues(alpha: 0.6);
    final first = (fromPx / dotPx).floor();
    final last = ((fromPx + size.width) / dotPx).ceil();
    for (var i = first; i <= last; i++) {
      final x = i * dotPx - fromPx;
      if (x < 0 || x > size.width) continue;
      if (i % (_dotsPerLabel + 1) == 0) {
        final seconds = i ~/ (_dotsPerLabel + 1) * stepSeconds;
        final text = TextPainter(
          text: TextSpan(
            text: formatTimecode(seconds * Duration.microsecondsPerSecond),
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(
          canvas,
          Offset(x - text.width / 2, (size.height - text.height) / 2),
        );
      } else {
        canvas.drawCircle(Offset(x, size.height / 2), 1.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.fromPx != fromPx ||
      old.pxPerSecond != pxPerSecond ||
      old.color != color;
}

/// Darkens media that the current drag is trimming away.
class _TrimmedShade extends StatelessWidget {
  const _TrimmedShade();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(child: ColoredBox(color: Color(0xA6000000)));
  }
}

class _SelectionFrame extends StatelessWidget {
  const _SelectionFrame();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: _ink(context), width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

class _TrimHandle extends StatelessWidget {
  const _TrimHandle({required this.edge});

  final TrimEdge edge;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(6);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _ink(context),
          borderRadius: edge == TrimEdge.start
              ? const BorderRadius.horizontal(left: radius)
              : const BorderRadius.horizontal(right: radius),
        ),
        child: Center(
          child: Container(
            width: 2,
            height: 18,
            decoration: BoxDecoration(
              color: _inkContrast(context),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ),
      ),
    );
  }
}

/// A clip shrunk to a square while reordering: its first frame, raised and
/// outlined when it is the [held] one.
class _ReorderSquare extends StatelessWidget {
  const _ReorderSquare({
    required this.clip,
    required this.shortEdgePx,
    this.held = false,
  });

  final domain.Clip clip;
  final int shortEdgePx;
  final bool held;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: held ? Border.all(color: colors.primary, width: 2) : null,
        boxShadow: held
            ? const [BoxShadow(color: Color(0x66000000), blurRadius: 8)]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: ThumbnailTile(
          uri: clip.sourceUri,
          timeUs: clip.isImage ? 0 : clip.startUs,
          minShortEdgePx: shortEdgePx,
          exact: false,
        ),
      ),
    );
  }
}
