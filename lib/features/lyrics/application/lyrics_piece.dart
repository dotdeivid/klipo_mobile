/// The pieces a lyrics scene draws: line `i` of the LRC (`i >= 0`), as the
/// style lays it out, or one of these.
abstract final class LyricsPiece {
  /// The waiting dots before the first sung line of the fragment.
  static const waiting = -1;

  /// The typewriter cursor.
  static const cursor = -2;
}
