import 'dart:math' as math;

import '../lyrics_layout.dart';
import '../lyrics_scene.dart';
import 'scene_helpers.dart';

/// Teleprompter: a centered list of the previous, current and next line.
/// The current one is full size; its neighbours smaller and dimmed. On each
/// line the list rises, easing out, centered on the moment it is sung.
LyricsScene teleprompterScene(LyricsLayout layout, int? fragmentStartUs) {
  final items = sungItems(layout.content.lines, fragmentStartUs);
  final box = layout.size;
  final times = changeTimes(items, _leadUs);
  double height(int k) => layout.pieceSize(items[k].piece).height;
  const gap = LyricsLayout.referenceFontSize * 0.2;

  /// Where item [j] sits, and how, while item [c] is the current one.
  LyricsPose slot(int j, int c) {
    var y = box.height / 2;
    if (j < c) {
      var edge = y - height(c) / 2;
      for (var m = c - 1; m >= j; m--) {
        y = edge - gap - height(m) * _small / 2;
        edge = y - height(m) * _small / 2;
      }
    } else if (j > c) {
      var edge = y + height(c) / 2;
      for (var m = c + 1; m <= j; m++) {
        y = edge + gap + height(m) * _small / 2;
        edge = y + height(m) * _small / 2;
      }
    }
    final distance = (j - c).abs();
    return LyricsPose(
      cy: y / box.height,
      sx: distance == 0 ? 1 : _small,
      sy: distance == 0 ? 1 : _small,
      alpha: switch (distance) {
        0 => 1,
        1 => _dim,
        _ => 0,
      },
    );
  }

  final shots = <LyricsShot>[];
  for (var k = 0; k < items.length; k++) {
    final startUs = times[k];
    final endUs = k + 1 < items.length ? times[k + 1] : LyricsScene.openEndUs;
    final sprites = <LyricsSprite>[];
    for (var j = math.max(0, k - 2); j <= k + 1 && j < items.length; j++) {
      final to = slot(j, k);
      if (k == 0) {
        if (to.alpha > 0) sprites.add(LyricsSprite.still(items[j].piece, to));
        continue;
      }
      final from = slot(j, k - 1);
      // The line leaving dims fast; the one arriving brightens slower.
      final fadeUs = j == k - 1
          ? 120000
          : j == k
          ? 450000
          : _changeUs;
      sprites.add(
        LyricsSprite(
          piece: items[j].piece,
          keys: sampledKeys(startUs, _changeUs, (t) {
            final moved = easeOut(t);
            final faded = easeOut(math.min(1, t * _changeUs / fadeUs));
            return LyricsPose(
              cy: lerp(from.cy, to.cy, moved),
              sx: lerp(from.sx, to.sx, faded),
              sy: lerp(from.sy, to.sy, faded),
              alpha: lerp(from.alpha, to.alpha, faded),
            );
          }),
        ),
      );
    }
    shots.add(LyricsShot(startUs, endUs, sprites));
  }
  return LyricsScene(shots);
}

const _leadUs = 250000;
const _changeUs = 550000;
const _small = 0.85;
const _dim = 0.5;
