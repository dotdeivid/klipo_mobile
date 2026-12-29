// Two clocks run in the editor and they must never be mixed by accident: a
// clip's speed makes source time and timeline time run at different rates.
// Each clock has its own type, so adding, comparing or passing one where the
// other is expected does not compile.
//
// Decisions (kept consistent across the app):
// * Each type is both a point and a length on its clock (like the `int` it
//   wraps): `endUs - startUs` is a [SourceUs] length, a clip's `durationUs`
//   is a [TimelineUs] length. There is no separate duration type.
// * [SourceUs] is the clock of a source file: a clip's `startUs`, `endUs`,
//   `limitStartUs`, `limitEndUs` and `sourceDurationUs`, a playback item's
//   source range, and what trims and cuts say about it.
// * [TimelineUs] is the clock of the project the user sees: a clip's
//   position and length on it, overlay and audio starts, playhead, seeks,
//   focus.
// * Spans that exist only on the timeline and are never compared with source
//   time (fades, transitions, speed ramps and their zoom/blur) stay plain
//   `int`; they are wrapped where they meet a typed value.
// * Persistence (JSON stays the same ints), the Pigeon messages and the
//   pixel math of the presentation unwrap with `.us` at the boundary.
// * Conversions between the clocks are `SpeedCurve.sourceAt` / `timelineAt`
//   (and `Clip.sourceOffset` / `timelineOffset`), the only places that mix
//   them on purpose.

/// Microseconds on a source file's clock. See the library comment.
extension type const SourceUs(int us) {
  static const zero = SourceUs(0);

  SourceUs operator +(SourceUs other) => SourceUs(us + other.us);
  SourceUs operator -(SourceUs other) => SourceUs(us - other.us);
  SourceUs operator -() => SourceUs(-us);
  SourceUs abs() => SourceUs(us.abs());
  bool operator <(SourceUs other) => us < other.us;
  bool operator <=(SourceUs other) => us <= other.us;
  bool operator >(SourceUs other) => us > other.us;
  bool operator >=(SourceUs other) => us >= other.us;

  int compareTo(SourceUs other) => us.compareTo(other.us);

  bool get isZero => us == 0;
  bool get isPositive => us > 0;
  bool get isNegative => us < 0;

  SourceUs min(SourceUs other) => us <= other.us ? this : other;
  SourceUs max(SourceUs other) => us >= other.us ? this : other;
  SourceUs clamp(SourceUs low, SourceUs high) =>
      SourceUs(us.clamp(low.us, high.us));
}

/// Microseconds on the timeline's clock. See the library comment.
extension type const TimelineUs(int us) {
  static const zero = TimelineUs(0);

  TimelineUs operator +(TimelineUs other) => TimelineUs(us + other.us);
  TimelineUs operator -(TimelineUs other) => TimelineUs(us - other.us);
  TimelineUs operator -() => TimelineUs(-us);
  TimelineUs abs() => TimelineUs(us.abs());
  bool operator <(TimelineUs other) => us < other.us;
  bool operator <=(TimelineUs other) => us <= other.us;
  bool operator >(TimelineUs other) => us > other.us;
  bool operator >=(TimelineUs other) => us >= other.us;

  int compareTo(TimelineUs other) => us.compareTo(other.us);

  bool get isZero => us == 0;
  bool get isPositive => us > 0;
  bool get isNegative => us < 0;

  TimelineUs min(TimelineUs other) => us <= other.us ? this : other;
  TimelineUs max(TimelineUs other) => us >= other.us ? this : other;
  TimelineUs clamp(TimelineUs low, TimelineUs high) =>
      TimelineUs(us.clamp(low.us, high.us));
}
