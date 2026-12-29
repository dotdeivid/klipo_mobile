import 'dart:math' as math;
import 'dart:ui' show Size;

import '../core/features/contracts/overlay_export.dart';
import 'sprite_scene.dart';

/// Renders piece [piece] of a scene to an image file and returns its path.
typedef SpritePieceRenderer = Future<String> Function(int piece);

/// The [scene] of an overlay lasting from [overlayStartUs] to [overlayEndUs]
/// (timeline) as the scene the engine draws in the export. Source
/// times become timeline times through [timelineAt]; the shots are cut to the
/// overlay's range, and each piece they use is rendered once by
/// [renderPiece]. [size] is the bitmap, the overlay's box at export scale.
/// Null when nothing shows in the range.
Future<SpriteSceneExport?> spriteSceneExport({
  required SpriteScene scene,
  required int overlayStartUs,
  required int overlayEndUs,
  required int Function(int sourceUs) timelineAt,
  required Size size,
  required SpritePieceRenderer renderPiece,
}) async {
  // Pieces are numbered in the order the first shot using them appears.
  final pieces = <int, int>{};
  final shots = <SpriteShotExport>[];
  for (final shot in scene.shots) {
    // Blinks count from where the shot starts in the source, as in the
    // preview, even when the overlay starts later; at the source's speed.
    final originUs = timelineAt(shot.startUs);
    final startUs = math.max(overlayStartUs, originUs);
    final endUs = shot.endUs >= SpriteScene.openEndUs
        ? overlayEndUs
        : math.min(overlayEndUs, timelineAt(shot.endUs));
    if (endUs <= startUs) continue;
    shots.add(
      SpriteShotExport(
        startUs: startUs,
        endUs: endUs,
        sprites: [
          for (final sprite in shot.sprites)
            SpriteExport(
              piece: pieces.putIfAbsent(sprite.piece, () => pieces.length),
              clip: [
                for (final r in sprite.clip) ...[
                  r.left,
                  r.top,
                  r.right,
                  r.bottom,
                ],
              ],
              keyTimes: [for (final key in sprite.keys) timelineAt(key.timeUs)],
              keys: [
                for (final key in sprite.keys) ...[
                  key.pose.cx,
                  key.pose.cy,
                  key.pose.sx,
                  key.pose.sy,
                  key.pose.alpha,
                  if (key.hold) 1 else 0,
                ],
              ],
              blinkPeriodUs: _timelineSpan(
                timelineAt,
                shot,
                sprite.blink?.periodUs,
              ),
              blinkOffUs: _timelineSpan(timelineAt, shot, sprite.blink?.offUs),
              blinkOriginUs: originUs,
            ),
        ],
      ),
    );
  }
  if (shots.isEmpty) return null;
  final paths = List.filled(pieces.length, '');
  for (final MapEntry(key: piece, value: index) in pieces.entries) {
    paths[index] = await renderPiece(piece);
  }
  return SpriteSceneExport(
    width: size.width.ceil(),
    height: size.height.ceil(),
    pieces: paths,
    shots: shots,
  );
}

/// How long [sourceUs] of source lasts on the timeline from [shot]'s start,
/// following the source's speed; 0 without it.
int _timelineSpan(
  int Function(int sourceUs) timelineAt,
  SpriteShot shot,
  int? sourceUs,
) => sourceUs == null
    ? 0
    : timelineAt(shot.startUs + sourceUs) - timelineAt(shot.startUs);
