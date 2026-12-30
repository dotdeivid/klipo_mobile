import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import '../editor/domain/overlay_motion.dart';
import 'sprite_scene.dart';

/// How far a slide moves, as a fraction of the piece's height.
const slideDistance = 0.6;

/// Scale of the small side of a zoom: where a zoom in starts and a zoom out
/// ends.
const zoomSmall = 0.3;

/// Scale of the big side of a zoom: where a zoom out starts and a zoom in
/// ends.
const zoomBig = 1.8;

/// The scene of an overlay's [OverlayMotion] over a still piece (piece 0), in
/// time relative to the overlay's start: the preview and the export both
/// draw it.
///
/// Poses are fractions of the scene's box, which is the piece's box grown
/// [scaleX] and [scaleY] times around its center, so a piece that slides or
/// zooms past its own box still shows (the export's bitmap is the box).
class OverlayMotionScene {
  const OverlayMotionScene({
    required this.scene,
    required this.scaleX,
    required this.scaleY,
  });

  final SpriteScene scene;
  final double scaleX;
  final double scaleY;

  /// The scene's box for a piece of [piece] size.
  Size boxOf(Size piece) => Size(piece.width * scaleX, piece.height * scaleY);
}

/// Builds the scene of [motion] for an overlay lasting [durationUs]. With
/// [letters] (the piece's reveal rectangles, see `letterRects` of the text
/// layout) the letters effect shows them one by one; without them it
/// behaves as a fade. [pieceScale] draws the piece that much smaller (the
/// export shrinks it to keep the scene's bitmap within the size limit); the
/// poses stay fractions of the box, so the geometry does not change.
OverlayMotionScene overlayMotionScene({
  required OverlayMotion motion,
  required int durationUs,
  List<Rect> letters = const [],
  double pieceScale = 1,
}) {
  final entry = _effective(motion.entry, letters);
  final exit = _effective(motion.exit, letters);
  final kinds = [?entry?.kind, ?exit?.kind];
  final zooms = kinds.any(
    (kind) =>
        kind == OverlayMotionKind.zoomIn || kind == OverlayMotionKind.zoomOut,
  );
  final scaleX = zooms ? zoomBig : 1.0;
  final scaleY = math.max(
    scaleX,
    kinds.contains(OverlayMotionKind.slide) ? 1 + 2 * slideDistance : 1.0,
  );

  SpritePose away(OverlayMotionKind kind, {required bool entering}) =>
      switch (kind) {
        OverlayMotionKind.slide => SpritePose(
          cy: 0.5 + (entering ? slideDistance : -slideDistance) / scaleY,
          sx: pieceScale,
          sy: pieceScale,
          alpha: 0,
        ),
        OverlayMotionKind.zoomIn => _zoomed(
          (entering ? zoomSmall : zoomBig) * pieceScale,
        ),
        OverlayMotionKind.zoomOut => _zoomed(
          (entering ? zoomBig : zoomSmall) * pieceScale,
        ),
        _ => SpritePose(sx: pieceScale, sy: pieceScale, alpha: 0),
      };
  final rest = SpritePose(sx: pieceScale, sy: pieceScale);
  final entryAway = entry == null ? null : away(entry.kind, entering: true);
  final exitAway = exit == null ? null : away(exit.kind, entering: false);
  final lettersIn = entry?.kind == OverlayMotionKind.letters;
  final lettersOut = exit?.kind == OverlayMotionKind.letters;
  final exitStartUs = durationUs - (exit?.lengthUs ?? 0);
  final count = math.max(letters.length, 1);

  List<SpriteKey> keysOf(int letter) {
    final keys = <SpriteKey>[];
    // A key at the time of the previous one replaces it.
    void add(int timeUs, SpritePose pose, {bool hold = false}) {
      if (keys.isNotEmpty && keys.last.timeUs == timeUs) keys.removeLast();
      keys.add(SpriteKey(timeUs, pose, hold: hold));
    }

    if (entry == null) {
      add(0, rest);
    } else if (lettersIn) {
      add(0, entryAway!);
      add(entry.lengthUs * letter ~/ count, rest, hold: true);
    } else {
      add(0, entryAway!);
      add(entry.lengthUs, rest);
    }
    if (exit != null) {
      if (lettersOut) {
        // The last letter goes first, once it has rested for a while: an
        // entry that fills all the time before the exit must not hide it.
        final slotUs = math.max(exit.lengthUs ~/ count, 1);
        var eraseUs =
            exitStartUs + exit.lengthUs * (count - 1 - letter) ~/ count;
        if (keys.last.timeUs >= eraseUs) eraseUs = keys.last.timeUs + slotUs;
        add(eraseUs, exitAway!, hold: true);
      } else {
        add(exitStartUs, rest);
        add(durationUs, exitAway!);
      }
    }
    return keys;
  }

  final perLetter = (lettersIn || lettersOut) && letters.isNotEmpty;
  final sprites = perLetter
      ? [
          for (var i = 0; i < letters.length; i++)
            Sprite(piece: 0, keys: keysOf(i), clip: [letters[i]]),
        ]
      : [Sprite(piece: 0, keys: keysOf(0))];
  return OverlayMotionScene(
    scene: SpriteScene([SpriteShot(0, SpriteScene.openEndUs, sprites)]),
    scaleX: scaleX,
    scaleY: scaleY,
  );
}

/// [edge] as the scene plays it: the letters effect without letters to
/// reveal is a fade.
MotionEdge? _effective(MotionEdge? edge, List<Rect> letters) =>
    edge != null && edge.kind == OverlayMotionKind.letters && letters.isEmpty
    ? MotionEdge(OverlayMotionKind.fade, edge.lengthUs)
    : edge;

SpritePose _zoomed(double scale) => SpritePose(sx: scale, sy: scale, alpha: 0);
