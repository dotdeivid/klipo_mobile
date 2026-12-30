import 'dart:async';

import '../domain/media_time.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'playback_plan.dart';

/// Shortest time between two reloads of a dragged slider that changes timing.
const sliderReloadGap = Duration(milliseconds: 250);

/// The preview of a slider being dragged: drafts of the editor's project the
/// player shows without editing it.
///
/// A draft that changes the timing needs a reload, which is expensive: the
/// first goes at once and, while the [sliderReloadGap] cooldown runs, only the
/// latest draft is kept (the latest edit wins). Such a draft is anchored to
/// the frame that was under the playhead in the editor's project, so every
/// draft keeps it instead of the position the previous draft moved it to.
class SliderPreviewSession {
  SliderPreviewSession({required this.isActive, required this.onReload});

  final bool Function() isActive;

  /// Reloads the player with [draft]; [point] is the frame to keep under the
  /// playhead, null when there is no anchor.
  final void Function(Project draft, SourcePoint? point) onReload;

  Project? _pending;
  Timer? _cooldown;

  /// The frame under the playhead in [_anchoredBase].
  SourcePoint? _anchorPoint;
  Project? _anchoredBase;

  /// [PlaybackPlan.of] of the last project asked for: a drag asks for the
  /// same base on every frame.
  Project? _planOf;
  PlaybackPlan? _plan;

  /// The plan of [base], computed once per project instance.
  PlaybackPlan basePlanOf(Project base) {
    if (!identical(_planOf, base)) {
      _plan = PlaybackPlan.of(base);
      _planOf = base;
    }
    return _plan!;
  }

  /// Anchors the draft [plan] of [base] (the editor's project, with the
  /// playhead at [positionUs]): one that changes the timing (its ranges
  /// differ from [base]'s) is anchored to the frame under the playhead; one
  /// that does not lets the playhead move freely again.
  void anchor(Project base, PlaybackPlan plan, TimelineUs positionUs) {
    if (plan.sameRangesAs(basePlanOf(base))) {
      _anchoredBase = null;
      _anchorPoint = null;
      return;
    }
    if (identical(_anchoredBase, base)) return;
    _anchoredBase = base;
    _anchorPoint = base.sourceAt(positionUs);
  }

  /// Forgets the anchor: the draft is over, so the next reload keeps the
  /// playhead where it is instead of jumping to a stale frame.
  void clearAnchor() {
    _anchoredBase = null;
    _anchorPoint = null;
  }

  /// Asks to reload with [draft]: at once, or after the cooldown if one is
  /// running (replacing the draft that waits).
  void requestReload(Project draft) {
    _pending = draft;
    if (!(_cooldown?.isActive ?? false)) _flush();
  }

  /// Drops the draft that waits: a committed project, or one back on the
  /// loaded playlist, replaces it.
  void discardPending() => _pending = null;

  void dispose() => _cooldown?.cancel();

  void _flush() {
    final draft = _pending;
    _pending = null;
    if (draft == null || !isActive()) return;
    _cooldown = Timer(sliderReloadGap, _flush);
    onReload(draft, _anchorPoint);
  }
}
