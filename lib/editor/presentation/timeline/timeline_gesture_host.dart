import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import 'timeline_constants.dart';
import 'timeline_layout.dart';
import 'timeline_scroll_controller.dart';

/// What the gesture controllers of the timeline share: the scroll state, the
/// current layout and selection (read through callbacks, so they are always
/// the view's latest), the way to ask the view to rebuild and the single
/// edge auto-scroll timer.
class TimelineGestureHost {
  TimelineGestureHost({
    required this.ref,
    required this.scroll,
    required this.layout,
    required this.selectedId,
    required this.trimming,
    required this.notify,
    required this.isMounted,
  });

  final WidgetRef ref;
  final TimelineScrollController scroll;
  final TimelineLayout Function() layout;
  final String? Function() selectedId;
  final bool Function() trimming;

  /// Runs a state mutation and rebuilds the view.
  final void Function(VoidCallback mutate) notify;
  final bool Function() isMounted;

  Timer? _autoScroll;

  /// Calls [tick] periodically while a piece is held, so it can scroll the
  /// timeline when the finger is near an edge.
  void startAutoScroll(VoidCallback tick) {
    _autoScroll?.cancel();
    _autoScroll = Timer.periodic(
      TimelineMetrics.reorderScrollTick,
      (_) => tick(),
    );
  }

  void stopAutoScroll() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  /// Pauses everything that moves the strip and flags the held state.
  void lift() {
    scroll.stopFling();
    scroll.stopFollow();
    ref.read(playbackProvider.notifier).pause();
    HapticFeedback.mediumImpact();
    ref.read(reorderingProvider.notifier).set(true);
  }

  /// Clears the held state.
  void drop() => ref.read(reorderingProvider.notifier).set(false);

  void dispose() => stopAutoScroll();
}
