import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show listEquals;

/// The pieces a lyrics scene draws: line `i` of the LRC (`i >= 0`), as the
/// style lays it out, or one of these.
abstract final class LyricsPiece {
  /// The waiting dots before the first sung line of the fragment.
  static const waiting = -1;

  /// The typewriter cursor.
  static const cursor = -2;
}

/// Where a sprite is at one time: its center as fractions of the overlay's
/// box, its scale and its opacity.
class LyricsPose {
  const LyricsPose({
    this.cx = 0.5,
    this.cy = 0.5,
    this.sx = 1,
    this.sy = 1,
    this.alpha = 1,
  });

  final double cx;
  final double cy;
  final double sx;
  final double sy;
  final double alpha;

  LyricsPose copyWith({
    double? cx,
    double? cy,
    double? sx,
    double? sy,
    double? alpha,
  }) => LyricsPose(
    cx: cx ?? this.cx,
    cy: cy ?? this.cy,
    sx: sx ?? this.sx,
    sy: sy ?? this.sy,
    alpha: alpha ?? this.alpha,
  );

  /// The pose [t] (0 to 1) of the way from this one to [to].
  LyricsPose lerp(LyricsPose to, double t) => LyricsPose(
    cx: cx + (to.cx - cx) * t,
    cy: cy + (to.cy - cy) * t,
    sx: sx + (to.sx - sx) * t,
    sy: sy + (to.sy - sy) * t,
    alpha: alpha + (to.alpha - alpha) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is LyricsPose &&
      other.cx == cx &&
      other.cy == cy &&
      other.sx == sx &&
      other.sy == sy &&
      other.alpha == alpha;

  @override
  int get hashCode => Object.hash(cx, cy, sx, sy, alpha);
}

/// A sprite reaches [pose] at [timeUs]: moving there linearly from the
/// previous key, or jumping there when [hold] is set.
class LyricsKey {
  const LyricsKey(this.timeUs, this.pose, {this.hold = false});

  final int timeUs;
  final LyricsPose pose;
  final bool hold;
}

/// Hidden for the last [offUs] of every [periodUs], counted from the start
/// of the sprite's shot.
class LyricsBlink {
  const LyricsBlink({required this.periodUs, required this.offUs});

  final int periodUs;
  final int offUs;
}

/// A piece of a laid out line drawn with a pose that changes over time:
/// the whole [piece], or only what shows through [clip] (rects as fractions
/// of the piece). Before its first key it has the first key's pose; after
/// the last, the last one's.
class LyricsSprite {
  const LyricsSprite({
    required this.piece,
    required this.keys,
    this.clip = const [],
    this.blink,
  });

  /// A sprite that keeps [pose].
  LyricsSprite.still(int piece, LyricsPose pose, {List<Rect> clip = const []})
    : this(piece: piece, keys: [LyricsKey(0, pose)], clip: clip);

  final int piece;
  final List<LyricsKey> keys;
  final List<Rect> clip;
  final LyricsBlink? blink;

  LyricsPose poseAt(int timeUs, int shotStartUs) {
    var pose = _keyedPose(timeUs);
    final blink = this.blink;
    if (blink != null && pose.alpha > 0) {
      final phase = (timeUs - shotStartUs) % blink.periodUs;
      if (phase >= blink.periodUs - blink.offUs) pose = pose.copyWith(alpha: 0);
    }
    return pose;
  }

  LyricsPose _keyedPose(int timeUs) {
    var low = 0;
    var high = keys.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (keys[mid].timeUs <= timeUs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0) return keys.first.pose;
    if (index == keys.length - 1) return keys.last.pose;
    final from = keys[index];
    final to = keys[index + 1];
    if (to.hold) return from.pose;
    return from.pose.lerp(
      to.pose,
      (timeUs - from.timeUs) / (to.timeUs - from.timeUs),
    );
  }
}

/// The sprites shown from [startUs] until [endUs] (song time).
class LyricsShot {
  const LyricsShot(this.startUs, this.endUs, this.sprites);

  final int startUs;
  final int endUs;
  final List<LyricsSprite> sprites;
}

/// What a lyrics style shows over the song: shots in order, never
/// overlapping. Built once per content (see the styles in lyrics_styles/);
/// a frame is then only a lookup.
class LyricsScene {
  const LyricsScene(this.shots);

  /// The end of a shot that lasts until the overlay ends.
  static const openEndUs = 1 << 50;

  final List<LyricsShot> shots;

  /// The shot shown at song time [songUs], if any.
  LyricsShot? shotAt(int songUs) {
    var low = 0;
    var high = shots.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (shots[mid].startUs <= songUs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0 || songUs >= shots[index].endUs) return null;
    return shots[index];
  }

  /// What is drawn at song time [songUs]; null when nothing is.
  LyricsFrame? frameAt(int songUs) {
    final shot = shotAt(songUs);
    if (shot == null) return null;
    final sprites = <LyricsSpriteState>[];
    for (final sprite in shot.sprites) {
      final pose = sprite.poseAt(songUs, shot.startUs);
      if (pose.alpha > 0) {
        sprites.add(LyricsSpriteState(sprite.piece, sprite.clip, pose));
      }
    }
    return sprites.isEmpty ? null : LyricsFrame(sprites);
  }
}

/// One sprite as drawn in a frame.
class LyricsSpriteState {
  const LyricsSpriteState(this.piece, this.clip, this.pose);

  final int piece;
  final List<Rect> clip;
  final LyricsPose pose;

  @override
  bool operator ==(Object other) =>
      other is LyricsSpriteState &&
      other.piece == piece &&
      other.pose == pose &&
      (identical(other.clip, clip) || listEquals(other.clip, clip));

  @override
  int get hashCode => Object.hash(piece, pose, clip.length);
}

/// What a lyrics overlay draws at one time; equal frames draw the same, so
/// the preview repaints only when it changes.
class LyricsFrame {
  const LyricsFrame(this.sprites);

  final List<LyricsSpriteState> sprites;

  @override
  bool operator ==(Object other) =>
      other is LyricsFrame && listEquals(other.sprites, sprites);

  @override
  int get hashCode => Object.hashAll(sprites);
}
