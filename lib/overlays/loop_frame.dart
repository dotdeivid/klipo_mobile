import 'dart:math' as math;

// The frame of a looping animation (a Lottie sticker) shown [elapsedUs] after
// its overlay starts. The single specification followed by this function and
// by the Kotlin one (loopFrameIndex, in LottiePiece.kt), each pinned by its
// own test (sticker_test.dart, LoopFrameTest.kt):
// 1. The animation lasts durationUs = round(frames / frameRate * 1e6) and
//    loops: its phase is elapsedUs modulo durationUs (never negative).
// 2. The frame shown is floor(phase * frameRate / 1e6), at most the last one.

/// How long a loop of [frames] at [frameRate] lasts.
int loopDurationUs(double frames, double frameRate) =>
    (frames / frameRate * 1000000).round();

/// The frame index shown [elapsedUs] after the start of a loop of [frames]
/// frames at [frameRate]; see the rules above.
int loopFrameIndex({
  required int elapsedUs,
  required double frames,
  required double frameRate,
}) {
  final durationUs = math.max(loopDurationUs(frames, frameRate), 1);
  final phase = elapsedUs % durationUs;
  final last = math.max(frames.ceil() - 1, 0);
  return math.min((phase * frameRate / 1000000).floor(), last);
}
