/// How an overlay moves in or out. Both edges share the kinds; what a kind
/// does depends on the edge (see lib/overlays/overlay_motion_scene.dart).
enum OverlayMotionKind {
  /// Fades in, or out.
  fade,

  /// Slides in from below, or out upwards, fading.
  slide,

  /// Grows (from small when entering, to big when leaving), fading.
  zoomIn,

  /// Shrinks (from big when entering, to small when leaving), fading.
  zoomOut,

  /// Text only: its letters appear one by one, or disappear last first.
  letters,
}

/// Length offered when an effect other than [OverlayMotionKind.letters] is
/// turned on.
const defaultMotionUs = 500000;

/// Length offered when [OverlayMotionKind.letters] is turned on.
const defaultLettersMotionUs = 1000000;

/// Shortest effect, and the step of the length slider.
const motionStepUs = 100000;

/// One end of an overlay's motion: a [kind] lasting [lengthUs] (positive).
class MotionEdge {
  const MotionEdge(this.kind, this.lengthUs);

  final OverlayMotionKind kind;
  final int lengthUs;

  /// The length a [kind] has when it is turned on.
  static int defaultLengthOf(OverlayMotionKind kind) =>
      kind == OverlayMotionKind.letters
      ? defaultLettersMotionUs
      : defaultMotionUs;

  @override
  bool operator ==(Object other) =>
      other is MotionEdge && other.kind == kind && other.lengthUs == lengthUs;

  @override
  int get hashCode => Object.hash(kind, lengthUs);
}

/// How an overlay enters and leaves: an optional [entry] effect over its
/// first moments and an optional [exit] over its last. Immutable.
class OverlayMotion {
  const OverlayMotion({this.entry, this.exit});

  /// No effect at either end.
  static const none = OverlayMotion();

  final MotionEdge? entry;
  final MotionEdge? exit;

  bool get isNone => entry == null && exit == null;

  /// The motion with [entry] and [exit] replaced where the flags say so
  /// (null removes the effect).
  OverlayMotion copyWith({
    MotionEdge? entry,
    MotionEdge? exit,
    bool setEntry = false,
    bool setExit = false,
  }) => OverlayMotion(
    entry: setEntry ? entry : this.entry,
    exit: setExit ? exit : this.exit,
  );

  /// The same motion shortened so entry and exit fit in [durationUs]; the
  /// exit gives way first.
  OverlayMotion fittedTo(int durationUs) {
    var entry = this.entry;
    var exit = this.exit;
    if (entry != null && entry.lengthUs > durationUs) {
      entry = durationUs > 0 ? MotionEdge(entry.kind, durationUs) : null;
    }
    if (exit != null) {
      final room = durationUs - (entry?.lengthUs ?? 0);
      if (room <= 0) {
        exit = null;
      } else if (exit.lengthUs > room) {
        exit = MotionEdge(exit.kind, room);
      }
    }
    return OverlayMotion(entry: entry, exit: exit);
  }

  @override
  bool operator ==(Object other) =>
      other is OverlayMotion && other.entry == entry && other.exit == exit;

  @override
  int get hashCode => Object.hash(entry, exit);
}
