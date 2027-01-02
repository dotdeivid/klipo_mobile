import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/media_time.dart';
import 'timeline_constants.dart';
import 'timeline_layout.dart';

/// What the finger is doing on the timeline.
enum TimelineGesture { none, scroll, pinch, trim }

/// Scroll, zoom, fling and follow-the-playhead state of the timeline.
///
/// Knows nothing about providers: scrubbing goes out through the callbacks
/// and the playback position comes in through [reportPosition] and
/// [moveToReportedPosition].
class TimelineScrollController {
  TimelineScrollController({
    required TickerProvider vsync,
    required this.onScrub,
    required this.onBeginScrub,
    required this.onEndScrub,
  }) {
    _fling = AnimationController.unbounded(vsync: vsync)
      ..addListener(_onFlingTick);
    _follow = vsync.createTicker((_) => _onFollowTick());
    _recenter = AnimationController(
      vsync: vsync,
      duration: TimelineMetrics.recenterDuration,
    )..addListener(_onRecenterTick);
  }

  /// New playhead shift after the scroll moved by [deltaPx] while the
  /// content stays still: the playhead advances with it until it reaches
  /// the right edge (minus [marginPx]), then the content scrolls instead.
  @visibleForTesting
  static double advancePlayheadShift({
    required double shift,
    required double deltaPx,
    required double viewportWidth,
    required double marginPx,
  }) {
    final half = viewportWidth / 2;
    final maxShift = math.max(0.0, half - marginPx);
    return (shift + deltaPx).clamp(-maxShift, maxShift);
  }

  /// Scrubs the preview to a timeline position.
  final void Function(TimelineUs positionUs) onScrub;

  /// A scrub starts: scroll or pinch while nothing else was interacting.
  final VoidCallback onBeginScrub;

  /// The scrub ends: nothing is scrolling or flinging anymore.
  final VoidCallback onEndScrub;

  /// Timeline x (logical px from the start) that sits under the playhead.
  final scrollPx = ValueNotifier<double>(0);

  /// Index of the half-viewport the playhead is in; drives tile rebuilds.
  final window = ValueNotifier<int>(0);

  /// Horizontal offset of the playhead from the viewport center: zero when
  /// paused, positive while it travels right during playback.
  final playheadShift = ValueNotifier<double>(0);

  late final AnimationController _fling;
  late final AnimationController _recenter;
  double _recenterFrom = 0;
  late final Ticker _follow;
  final _sinceReport = Stopwatch();

  /// Layout the scroll is measured against; set on every build.
  late TimelineLayout layout;

  double viewportWidth = 0;
  double? pxPerSecond;
  double minPxPerSecond = 1;

  TimelineGesture gesture = TimelineGesture.none;
  bool _flinging = false;
  double _pinchStartPxPerSecond = 0;

  int _reportedPositionUs = 0;

  /// Whether the last native report moved forward. Right after play the
  /// player holds its position while audio starts; extrapolating then would
  /// run ahead and snap back on the next report.
  bool _advancing = false;

  double get halfViewport => viewportWidth / 2;

  bool get interacting => gesture != TimelineGesture.none || _flinging;

  bool get isFollowing => _follow.isActive;

  void dispose() {
    _fling.dispose();
    _follow.dispose();
    _recenter.dispose();
    playheadShift.dispose();
    scrollPx.dispose();
    window.dispose();
  }

  /// Converts a point of the widget to a timeline x.
  double timelineX(Offset local) =>
      scrollPx.value - halfViewport - playheadShift.value + local.dx;

  /// Viewport x where the timeline starts.
  double get stripLeftPx => halfViewport + playheadShift.value - scrollPx.value;

  /// Repaints when the strip or the playhead moves.
  late final Listenable movement = Listenable.merge([scrollPx, playheadShift]);

  // Zoom

  /// Zoom limits stay fixed while a trim changes the duration, so skip this
  /// then.
  void updateZoomLimits(TimelineUs duration) {
    final durationSeconds = math.max(
      duration.us / 1e6,
      TimelineMetrics.minZoomDurationSeconds,
    );
    // At the minimum zoom the whole project fits in most of the viewport.
    minPxPerSecond = math.min(
      viewportWidth * TimelineMetrics.minZoomViewportShare / durationSeconds,
      TimelineMetrics.defaultPxPerSecond,
    );
    pxPerSecond = (pxPerSecond ?? TimelineMetrics.defaultPxPerSecond).clamp(
      minPxPerSecond,
      TimelineMetrics.maxPxPerSecond,
    );
  }

  /// Zooms by [scale] from the zoom the pinch started with, keeping the
  /// frame under the playhead.
  void updatePinch(double scale) {
    final positionUs = scrollPx.value / layout.pxPerUs;
    pxPerSecond = (_pinchStartPxPerSecond * scale).clamp(
      minPxPerSecond,
      TimelineMetrics.maxPxPerSecond,
    );
    layout = TimelineLayout(
      project: layout.project,
      pxPerSecond: pxPerSecond!,
      tileExtentPx: TimelineMetrics.stripHeight,
      rows: layout.rows,
      trim: layout.trim,
    );
    setScroll(positionUs * layout.pxPerUs, scrub: false);
  }

  // Scrolling

  void setScroll(double px, {required bool scrub}) {
    final value = px.clamp(0.0, layout.scrollWidthPx);
    scrollPx.value = value;
    if (halfViewport > 0) window.value = (value / halfViewport).floor();
    if (scrub) onScrub(layout.timeAtX(value));
  }

  // Following the playback position

  void startFollow() {
    _recenter.stop();
    if (!_follow.isActive) _follow.start();
  }

  /// Stops following and glides the playhead back to the center.
  void stopFollow() {
    _follow.stop();
    if (playheadShift.value == 0 || _recenter.isAnimating) return;
    _recenterFrom = playheadShift.value;
    _recenter.forward(from: 0);
  }

  void _onRecenterTick() {
    final eased = Curves.easeOutCubic.transform(_recenter.value);
    playheadShift.value = _recenterFrom * (1 - eased);
  }

  /// Records a native position report for [moveToReportedPosition] and the
  /// follow ticks to extrapolate from.
  void reportPosition(TimelineUs position) {
    _advancing = position.us > _reportedPositionUs;
    _reportedPositionUs = position.us;
    _sinceReport.reset();
    _sinceReport.start();
  }

  void moveToReportedPosition(TimelineUs position) {
    if (interacting || _follow.isActive) return;
    if (playheadShift.value != 0 && !_recenter.isAnimating) {
      playheadShift.value = 0;
    }
    setScroll(position.us * layout.pxPerUs, scrub: false);
  }

  /// Extrapolates between native position reports for a smooth follow,
  /// never moving backwards by less than
  /// [TimelineMetrics.maxHeldRegressionUs].
  void _onFollowTick() {
    if (interacting) return;
    final extrapolatedUs = _advancing
        ? math.min(
            _sinceReport.elapsedMicroseconds,
            TimelineMetrics.maxExtrapolationUs,
          )
        : 0;
    final estimatedUs = _reportedPositionUs + extrapolatedUs;
    final displayedUs = scrollPx.value / layout.pxPerUs;
    final regressionUs = displayedUs - estimatedUs;
    if (regressionUs > 0 &&
        regressionUs < TimelineMetrics.maxHeldRegressionUs) {
      return;
    }
    final before = scrollPx.value;
    setScroll(estimatedUs * layout.pxPerUs, scrub: false);
    playheadShift.value = advancePlayheadShift(
      shift: playheadShift.value,
      deltaPx: scrollPx.value - before,
      viewportWidth: viewportWidth,
      marginPx: TimelineMetrics.playheadEdgeMarginPx,
    );
  }

  // Gestures

  /// Remembers the zoom a pinch starts from and stops any fling.
  void beginScale() {
    stopFling();
    _pinchStartPxPerSecond = pxPerSecond!;
  }

  /// Enters scroll or pinch, starting a scrub if none is running.
  void beginGesture(TimelineGesture next) {
    if (gesture == TimelineGesture.trim) return;
    final wasInteracting = interacting;
    gesture = next;
    if (!wasInteracting) {
      _follow.stop();
      onBeginScrub();
    }
  }

  /// Ends a scroll or pinch: a fast enough scroll keeps moving by fling
  /// ([velocity] in px/s, positive scrolling forward).
  void endScale(double velocity) {
    final ended = gesture;
    gesture = TimelineGesture.none;
    if (ended == TimelineGesture.scroll &&
        velocity.abs() >= TimelineMetrics.minFlingVelocity) {
      _flinging = true;
      _fling.animateWith(
        ClampingScrollSimulation(position: scrollPx.value, velocity: velocity),
      );
      _fling.addStatusListener(_onFlingStatus);
    } else {
      endScrub();
    }
  }

  void _onFlingTick() {
    final atBound = _fling.value <= 0 || _fling.value >= layout.scrollWidthPx;
    setScroll(_fling.value, scrub: true);
    if (atBound) {
      stopFling();
      endScrub();
    }
  }

  void _onFlingStatus(AnimationStatus status) {
    if (status.isAnimating) return;
    _fling.removeStatusListener(_onFlingStatus);
    _flinging = false;
    endScrub();
  }

  /// Stops a fling; the scrub it belongs to continues with the new gesture.
  void stopFling() {
    _fling.removeStatusListener(_onFlingStatus);
    _fling.stop();
    _flinging = false;
  }

  void endScrub() {
    if (interacting) return;
    onEndScrub();
  }
}
