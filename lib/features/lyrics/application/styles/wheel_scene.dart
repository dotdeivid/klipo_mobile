import 'dart:math' as math;

import '../../../../overlays/sprite_scene.dart';
import '../lyrics_layout.dart';
import 'scene_helpers.dart';

/// Wheel: one centered line that rises slowly while it is sung. On the next
/// line it turns like a wheel on a horizontal axis: the old line goes up,
/// flattens and fades while the new one unfolds from below.
SpriteScene wheelScene(LyricsLayout layout, int? fragmentStartUs) {
  final items = sungItems(layout.content.lines, fragmentStartUs);
  final box = layout.size;
  final times = changeTimes(items, _leadUs);
  const em = LyricsLayout.referenceFontSize;
  final center = box.height / 2;

  /// When item [k] is at rest (its turn done) and how far it has risen by
  /// [timeUs], in box fractions.
  int restUs(int k) => times[k] + (k == 0 ? 0 : _turnUs);
  double risen(int k, int timeUs) =>
      math.min(
        _maxRise,
        _risePerSecond * math.max(0, timeUs - restUs(k)) / 1e6,
      ) *
      em /
      box.height;

  final shots = <SpriteShot>[];
  for (var k = 0; k < items.length; k++) {
    final startUs = times[k];
    final endUs = k + 1 < items.length ? times[k + 1] : SpriteScene.openEndUs;
    final rest = SpritePose(cy: center / box.height);
    final riseEnd = restUs(k) + (_maxRise / _risePerSecond * 1e6).round();
    final rising = [
      SpriteKey(restUs(k), rest),
      SpriteKey(riseEnd, rest.copyWith(cy: rest.cy - risen(k, riseEnd))),
    ];
    final sprites = <Sprite>[];
    if (k == 0) {
      sprites.add(Sprite(piece: items[k].piece, keys: rising));
    } else {
      final fromCy = rest.cy - risen(k - 1, startUs);
      sprites.add(
        Sprite(
          piece: items[k - 1].piece,
          keys: sampledKeys(startUs, _turnUs, (t) {
            final e = easeInOut(t);
            return SpritePose(
              cy: fromCy - 0.7 * em / box.height * e,
              sx: lerp(1, 0.96, e),
              sy: lerp(1, 0.4, e),
              alpha: 1 - e,
            );
          }),
        ),
      );
      sprites.add(
        Sprite(
          piece: items[k].piece,
          keys: [
            ...sampledKeys(startUs, _turnUs, (t) {
              final e = easeInOut(t);
              return SpritePose(
                cy: rest.cy + 1.7 * em / box.height * (1 - e),
                sx: lerp(0.96, 1, e),
                sy: lerp(0.4, 1, e),
                alpha: e,
              );
            }),
            rising.last,
          ],
        ),
      );
    }
    shots.add(SpriteShot(startUs, endUs, sprites));
  }
  return SpriteScene(shots);
}

const _leadUs = 250000;
const _turnUs = 500000;

/// Rise while sung, in font sizes per second, and at most.
const _risePerSecond = 0.2;
const _maxRise = 0.8;
