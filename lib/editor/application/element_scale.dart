/// Smallest and largest scale an element (a clip on the canvas or an
/// overlay) can take, whether pinched or typed.
const minElementScale = 0.1;
const maxElementScale = 10.0;

/// The total twist of a two-finger rotation: the recognizer's angle jumps by
/// 360° across the horizontal, so whole turns are counted to undo the jump.
class TwistTracker {
  double _last = 0;
  int _turns = 0;

  /// Starts a new gesture.
  void reset() {
    _last = 0;
    _turns = 0;
  }

  /// The twist so far, in degrees, for the recognizer's [rotationDegrees].
  double twist(double rotationDegrees) {
    final step = rotationDegrees - _last;
    if (step > 180) _turns -= 1;
    if (step < -180) _turns += 1;
    _last = rotationDegrees;
    return rotationDegrees + _turns * 360;
  }
}
