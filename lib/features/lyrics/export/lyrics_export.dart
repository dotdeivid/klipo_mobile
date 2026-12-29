import 'dart:math' as math;

import '../../editor/application/lyrics_layout.dart';
import '../../editor/application/lyrics_scene.dart';
import '../../editor/application/lyrics_styles/lyrics_styles.dart';
import '../../editor/application/overlay_text_layout.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/lyrics_clock.dart';
import '../../editor/domain/overlay.dart';
import '../../engine/engine_ports.dart';
import 'overlay_renderer.dart';

/// The scene of lyrics [overlay] for the export, the same the preview
/// draws (see [lyricsSceneOf]), in timeline time (see [LyricsClock], with
/// the project's [audios]): shots cut to the overlay's range, and each
/// piece they use rendered once by [render] at [fontSize], downscaled with
/// the box like texts. Null when nothing shows in the range.
Future<LyricsSceneMessage?> lyricsSceneMessage(
  Overlay overlay,
  LyricsContent content,
  double fontSize,
  LyricsPieceRenderer render,
  List<Clip> audios,
) async {
  final layout = LyricsLayout.of(content);
  final clock = LyricsClock.of(overlay, content, audios);
  final scene = lyricsSceneOf(content, clock.songAt(overlay.startUs));
  final drawSize = fontSize * overlayPngScale(layout.sizeAt(fontSize));
  final box = layout.sizeAt(drawSize);

  final pieces = <int, int>{};
  final shots = <LyricsShotMessage>[];
  for (final shot in scene.shots) {
    // Blinks count from where the shot starts in the song, as in the
    // preview, even when the overlay starts later; at the audio's speed.
    final originUs = clock.timelineAt(shot.startUs);
    final startUs = math.max(overlay.startUs, originUs);
    final endUs = shot.endUs >= LyricsScene.openEndUs
        ? overlay.endUs
        : math.min(overlay.endUs, clock.timelineAt(shot.endUs));
    if (endUs <= startUs) continue;
    shots.add(
      LyricsShotMessage(
        startUs: startUs,
        endUs: endUs,
        sprites: [
          for (final sprite in shot.sprites)
            LyricsSpriteMessage(
              piece: pieces.putIfAbsent(sprite.piece, () => pieces.length),
              clip: [
                for (final r in sprite.clip) ...[
                  r.left,
                  r.top,
                  r.right,
                  r.bottom,
                ],
              ],
              keyTimes: [
                for (final key in sprite.keys) clock.timelineAt(key.timeUs),
              ],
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
              blinkPeriodUs: _timelineSpan(clock, shot, sprite.blink?.periodUs),
              blinkOffUs: _timelineSpan(clock, shot, sprite.blink?.offUs),
              blinkOriginUs: originUs,
            ),
        ],
      ),
    );
  }
  if (shots.isEmpty) return null;
  final paths = List.filled(pieces.length, '');
  for (final MapEntry(key: piece, value: index) in pieces.entries) {
    paths[index] = await render(content, piece, drawSize);
  }
  return LyricsSceneMessage(
    width: box.width.ceil(),
    height: box.height.ceil(),
    pieces: paths,
    shots: shots,
  );
}

/// How long [songUs] of song lasts on the timeline from [shot]'s start,
/// following the audio's speed; 0 without it.
int _timelineSpan(LyricsClock clock, LyricsShot shot, int? songUs) =>
    songUs == null
    ? 0
    : clock.timelineAt(shot.startUs + songUs) - clock.timelineAt(shot.startUs);
