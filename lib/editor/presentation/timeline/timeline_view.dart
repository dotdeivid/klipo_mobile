import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../domain/project.dart';
import '../../domain/project_edits.dart';
import 'thumbnail_tile.dart';
import 'timeline_layout.dart';

enum _Gesture { none, scroll, pinch, trim }

/// Thumbnail strip under a fixed, centered playhead.
///
/// Dragging moves the strip and scrubs the preview, a fling keeps it moving,
/// and a pinch zooms around the playhead. Tapping a clip selects it; dragging
/// one of its handles trims it. During playback the strip follows the
/// position. Scrolling only moves a transform: the tiles are rebuilt only
/// when the visible window crosses half a viewport.
class TimelineView extends ConsumerStatefulWidget {
  const TimelineView({super.key});

  @override
  ConsumerState<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends ConsumerState<TimelineView>
    with TickerProviderStateMixin {
  static const _height = 96.0;
  static const _stripHeight = 56.0;
  static const _stripTop = (_height - _stripHeight) / 2;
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

  _Gesture _gesture = _Gesture.none;
  bool _flinging = false;
  double _pinchStartPxPerSecond = 0;

  // Trim drag.
  double _trimStartFocalX = 0;
  int _trimBaseEdgeUs = 0;

  int _reportedPositionUs = 0;

  /// Whether the last native report moved forward. Right after play the
  /// player holds its position while audio starts; extrapolating then would
  /// run ahead and snap back on the next report.
  bool _advancing = false;

  double get _halfViewport => _viewportWidth / 2;

  bool get _interacting => _gesture != _Gesture.none || _flinging;

  @override
  void dispose() {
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
        if (_gesture != _Gesture.trim) _updateZoomLimits(project.durationUs);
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

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _onTapUp,
          onScaleStart: _onScaleStart,
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
          child: SizedBox(
            height: _height,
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
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final span in _layout.visibleClips(fromPx, toPx))
          Positioned(
            key: ValueKey(span.clip.id),
            left: span.leftPx + _clipGapPx,
            top: _stripTop,
            width: math.max(0, span.widthPx - 2 * _clipGapPx),
            height: _stripHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final tile in span.tiles)
                          Positioned(
                            key: ValueKey(tile.timeUs),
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
                    right:
                        span.widthPx - span.activeRightPx + _handleWidthPx + 4,
                    top: 4,
                    child: _DurationBadge(span.clip.durationUs),
                  ),
                ],
              ],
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
    final value = px.clamp(0.0, _layout.totalWidthPx);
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

  void _onTapUp(TapUpDetails details) {
    final notifier = ref.read(editorProvider.notifier);
    final x = _timelineX(details.localPosition);
    final y = details.localPosition.dy;
    final onStrip = y >= _stripTop && y <= _stripTop + _stripHeight;
    if (!onStrip || x < 0 || x >= _layout.totalWidthPx) {
      if (_selectedClipId != null) notifier.toggleSelection(null);
      return;
    }
    final project = _layout.project;
    final location = project.locate((x / _layout.pxPerUs).round());
    if (location != null) {
      notifier.toggleSelection(project.clips[location.clipIndex].id);
    }
  }

  /// The handle of the selected clip under [local], if any.
  TrimEdge? _handleAt(Offset local) {
    final clipId = _selectedClipId;
    if (clipId == null) return null;
    final project = _layout.project;
    final index = project.indexOfClip(clipId);
    if (index < 0) return null;
    final y = local.dy;
    if (y < _stripTop - _handleHitSlopPx ||
        y > _stripTop + _stripHeight + _handleHitSlopPx) {
      return null;
    }
    final leftPx = project.clipStartUs(index) * _layout.pxPerUs;
    final rightPx = leftPx + project.clips[index].durationUs * _layout.pxPerUs;
    final x = _timelineX(local);
    const center = _handleWidthPx / 2;
    final toStart = (x - (leftPx + center)).abs();
    final toEnd = (x - (rightPx - center)).abs();
    if (math.min(toStart, toEnd) > center + _handleHitSlopPx) return null;
    return toStart <= toEnd ? TrimEdge.start : TrimEdge.end;
  }

  void _onScaleStart(ScaleStartDetails details) {
    _stopFling();
    _pinchStartPxPerSecond = _pxPerSecond!;
    if (details.pointerCount >= 2) {
      _beginGesture(_Gesture.pinch);
      return;
    }
    final edge = _handleAt(details.localFocalPoint);
    if (edge != null && _gesture == _Gesture.none) {
      _gesture = _Gesture.trim;
      _follow.stop();
      final clipId = _selectedClipId!;
      final clip = _layout.project.clips[_layout.project.indexOfClip(clipId)];
      _trimStartFocalX = details.localFocalPoint.dx;
      _trimBaseEdgeUs = edge == TrimEdge.start ? clip.startUs : clip.endUs;
      ref.read(editorProvider.notifier).beginTrim(clipId, edge);
      return;
    }
    _beginGesture(_Gesture.scroll);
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
    final dxUs = ((focalX - _trimStartFocalX) / pxPerUs).round();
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
    _gesture = _Gesture.none;
    if (gesture == _Gesture.trim) {
      // The playback controller moves the playhead to the edited edge.
      ref.read(editorProvider.notifier).endTrim();
      return;
    }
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
    final atBound = _fling.value <= 0 || _fling.value >= _layout.totalWidthPx;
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
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: Text(
            formatClipDuration(durationUs),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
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
