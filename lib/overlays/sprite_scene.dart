import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show listEquals;

// Generic 2D animation primitive: an overlay animated in time is a scene of
// sprites (laid out pieces of the content) that move, scale and fade. The
// preview draws a scene frame by frame; the export sends it to the native
// engine as a SpriteSceneMessage (see sprite_export.dart). What the pieces
// are, and how they are drawn, belongs to the feature that builds the scene.
//
// Evaluation rules, the single specification followed by the Dart evaluator
// below and by the Kotlin one (SpriteFrame, in SpriteBitmapOverlay.kt), each
// pinned by its own tests (lyrics_frame_test.dart, SpriteFrameTest.kt):
// 1. The shot shown at a time is the last one that started at or before it,
//    if the time is before its end; otherwise nothing is drawn.
// 2. A sprite's pose is that of the last key at or before the time (the first
//    key's before it). Towards the next key it moves linearly, unless that
//    key is a hold: then it jumps there when the time reaches it.
// 3. A blinking sprite is hidden for the last offUs of every periodUs, counted
//    from the start of its shot; a sprite that is fully transparent is not
//    drawn.

/// Where a sprite is at one time: its center as fractions of the overlay's
/// box, its scale and its opacity.
class SpritePose {
  const SpritePose({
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

  SpritePose copyWith({
    double? cx,
    double? cy,
    double? sx,
    double? sy,
    double? alpha,
  }) => SpritePose(
    cx: cx ?? this.cx,
    cy: cy ?? this.cy,
    sx: sx ?? this.sx,
    sy: sy ?? this.sy,
    alpha: alpha ?? this.alpha,
  );

  /// The pose [t] (0 to 1) of the way from this one to [to].
  SpritePose lerp(SpritePose to, double t) => SpritePose(
    cx: cx + (to.cx - cx) * t,
    cy: cy + (to.cy - cy) * t,
    sx: sx + (to.sx - sx) * t,
    sy: sy + (to.sy - sy) * t,
    alpha: alpha + (to.alpha - alpha) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is SpritePose &&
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
class SpriteKey {
  const SpriteKey(this.timeUs, this.pose, {this.hold = false});

  final int timeUs;
  final SpritePose pose;
  final bool hold;
}

/// Hidden for the last [offUs] of every [periodUs], counted from the start
/// of the sprite's shot.
class SpriteBlink {
  const SpriteBlink({required this.periodUs, required this.offUs});

  final int periodUs;
  final int offUs;
}

/// A piece of the content drawn with a pose that changes over time:
/// the whole [piece], or only what shows through [clip] (rects as fractions
/// of the piece). Before its first key it has the first key's pose; after
/// the last, the last one's.
class Sprite {
  const Sprite({
    required this.piece,
    required this.keys,
    this.clip = const [],
    this.blink,
  });

  /// A sprite that keeps [pose].
  Sprite.still(int piece, SpritePose pose, {List<Rect> clip = const []})
    : this(piece: piece, keys: [SpriteKey(0, pose)], clip: clip);

  final int piece;
  final List<SpriteKey> keys;
  final List<Rect> clip;
  final SpriteBlink? blink;

  SpritePose poseAt(int timeUs, int shotStartUs) {
    var pose = _keyedPose(timeUs);
    final blink = this.blink;
    if (blink != null && pose.alpha > 0) {
      final phase = (timeUs - shotStartUs) % blink.periodUs;
      if (phase >= blink.periodUs - blink.offUs) pose = pose.copyWith(alpha: 0);
    }
    return pose;
  }

  SpritePose _keyedPose(int timeUs) {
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

/// The sprites shown from [startUs] until [endUs] (source time).
class SpriteShot {
  const SpriteShot(this.startUs, this.endUs, this.sprites);

  final int startUs;
  final int endUs;
  final List<Sprite> sprites;
}

/// What an animated overlay shows over its source time: shots in order,
/// never overlapping. Built once per content; a frame is then only a lookup.
class SpriteScene {
  const SpriteScene(this.shots);

  /// The end of a shot that lasts until the overlay ends.
  static const openEndUs = 1 << 50;

  final List<SpriteShot> shots;

  /// The shot shown at source time [sourceUs], if any.
  SpriteShot? shotAt(int sourceUs) {
    var low = 0;
    var high = shots.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (shots[mid].startUs <= sourceUs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0 || sourceUs >= shots[index].endUs) return null;
    return shots[index];
  }

  /// What is drawn at source time [sourceUs]; null when nothing is.
  SpriteFrame? frameAt(int sourceUs) {
    final shot = shotAt(sourceUs);
    if (shot == null) return null;
    final sprites = <SpriteState>[];
    for (final sprite in shot.sprites) {
      final pose = sprite.poseAt(sourceUs, shot.startUs);
      if (pose.alpha > 0) {
        sprites.add(SpriteState(sprite.piece, sprite.clip, pose));
      }
    }
    return sprites.isEmpty ? null : SpriteFrame(sprites);
  }
}

/// One sprite as drawn in a frame.
class SpriteState {
  const SpriteState(this.piece, this.clip, this.pose);

  final int piece;
  final List<Rect> clip;
  final SpritePose pose;

  @override
  bool operator ==(Object other) =>
      other is SpriteState &&
      other.piece == piece &&
      other.pose == pose &&
      (identical(other.clip, clip) || listEquals(other.clip, clip));

  @override
  int get hashCode => Object.hash(piece, pose, clip.length);
}

/// What an animated overlay draws at one time; equal frames draw the same, so
/// the preview repaints only when it changes.
class SpriteFrame {
  const SpriteFrame(this.sprites);

  final List<SpriteState> sprites;

  @override
  bool operator ==(Object other) =>
      other is SpriteFrame && listEquals(other.sprites, sprites);

  @override
  int get hashCode => Object.hashAll(sprites);
}
