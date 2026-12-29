import 'dart:math' as math;

import '../../../../overlays/sprite_scene.dart';
import '../../domain/lyric_line.dart';
import '../lyrics_animation.dart';
import '../lyrics_piece.dart';

/// One step of the sung sequence: a piece and when it starts (song time).
typedef LyricsItem = ({int piece, int startUs});

/// What styles that keep the last state through pauses show, in order: the
/// waiting dots from [fragmentStartUs] when no line is sung then, the line
/// sung then otherwise, and every later line with text. Without a fragment
/// start, every line with text.
List<LyricsItem> sungItems(List<LyricLine> lines, int? fragmentStartUs) {
  final items = <LyricsItem>[];
  int? current;
  if (fragmentStartUs != null) {
    current = LyricsAnimation.lineIndexAt(lines, fragmentStartUs);
    final first = LyricsAnimation.firstSungAfter(lines, fragmentStartUs);
    if (first != null && first > fragmentStartUs) {
      items.add((piece: LyricsPiece.waiting, startUs: fragmentStartUs));
    }
  }
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.text.isEmpty) continue;
    if (fragmentStartUs != null &&
        i != current &&
        line.startUs < fragmentStartUs) {
      continue;
    }
    items.add((piece: i, startUs: line.startUs));
  }
  return items;
}

/// When the change to each item of [items] starts: [leadUs] before it is
/// sung (the first one, when it is), never before the previous change.
List<int> changeTimes(List<LyricsItem> items, int leadUs) {
  final times = <int>[];
  for (var k = 0; k < items.length; k++) {
    final start = k == 0 ? items[k].startUs : items[k].startUs - leadUs;
    times.add(k == 0 ? start : math.max(start, times[k - 1] + 1));
  }
  return times;
}

/// Keys every sixth of [durationUs] from [startUs], with the pose [poseAt]
/// gives at that fraction (0 to 1) of the way: a curve drawn as short
/// straight moves, which both the preview and the export follow.
List<SpriteKey> sampledKeys(
  int startUs,
  int durationUs,
  SpritePose Function(double t) poseAt, {
  int steps = 6,
}) => [
  for (var s = 0; s <= steps; s++)
    SpriteKey(startUs + durationUs * s ~/ steps, poseAt(s / steps)),
];

/// Fast at first, slow at the end.
double easeOut(double t) => 1 - math.pow(1 - t, 3).toDouble();

/// Speeds up, then brakes.
double easeInOut(double t) =>
    t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;

double lerp(double a, double b, double t) => a + (b - a) * t;
