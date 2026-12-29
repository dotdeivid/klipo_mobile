import 'playback_plan.dart';

/// What the native player holds, or was last asked to: the playlist, the
/// video mute (which outlives loads) and the canvas shape it composes on.
class PreviewSnapshot {
  const PreviewSnapshot(
    this.plan, {
    this.muted = false,
    this.canvasRatio = 16 / 9,
  });

  final PlaybackPlan plan;
  final bool muted;

  /// Width / height of the canvas the playlist was loaded for.
  final double canvasRatio;

  PreviewSnapshot copyWith({
    PlaybackPlan? plan,
    bool? muted,
    double? canvasRatio,
  }) => PreviewSnapshot(
    plan ?? this.plan,
    muted: muted ?? this.muted,
    canvasRatio: canvasRatio ?? this.canvasRatio,
  );
}

/// How the player must change to play a new snapshot.
enum PreviewChange { none, live, reload }

/// Decides, in one place, how to bring the player from one snapshot to the
/// next: nothing, the values that change live (filters, adjustments, fades,
/// transition spans, sound: see [LiveAspect]), or a reload of the playlist
/// when its ranges or the canvas changed.
abstract final class PreviewDiffApplier {
  /// The change [next] needs from a player that holds [current].
  static PreviewChange diff(PreviewSnapshot current, PreviewSnapshot next) {
    // The engine composes on the canvas: a new shape needs a reload.
    if (current.canvasRatio != next.canvasRatio ||
        !next.plan.sameRangesAs(current.plan)) {
      return PreviewChange.reload;
    }
    if (current.muted != next.muted ||
        next.plan.liveChangesFrom(current.plan).isNotEmpty) {
      return PreviewChange.live;
    }
    return PreviewChange.none;
  }

  /// Runs [onLive] or [onReload] as [diff] says, and returns the change.
  static PreviewChange apply(
    PreviewSnapshot current,
    PreviewSnapshot next, {
    required void Function() onLive,
    required void Function() onReload,
  }) {
    final change = diff(current, next);
    switch (change) {
      case PreviewChange.none:
        break;
      case PreviewChange.live:
        onLive();
      case PreviewChange.reload:
        onReload();
    }
    return change;
  }
}
