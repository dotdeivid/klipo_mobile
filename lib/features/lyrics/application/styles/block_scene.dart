import '../../../../overlays/sprite_scene.dart';
import '../lyrics_animation.dart';
import '../lyrics_layout.dart';
import '../lyrics_piece.dart';

/// Block: each line is a block of left-aligned rows from the top of the
/// box, growing down as it fills; its words (or the whole line) fade in, and
/// it leaves with a hard cut. Pauses show nothing; the waiting dots stand
/// until the first sung line.
SpriteScene blockScene(LyricsLayout layout, int? fragmentStartUs) {
  final lines = layout.content.lines;
  final shots = <SpriteShot>[];
  // Pieces are as wide as the box; this puts one's top at the box's.
  SpritePose atTop(int piece, {double alpha = 1}) => SpritePose(
    cy: layout.pieceSize(piece).height / 2 / layout.size.height,
    alpha: alpha,
  );
  if (fragmentStartUs != null) {
    final first = LyricsAnimation.firstSungAfter(lines, fragmentStartUs);
    if (first != null && first > fragmentStartUs) {
      shots.add(
        SpriteShot(fragmentStartUs, first, [
          Sprite.still(LyricsPiece.waiting, atTop(LyricsPiece.waiting)),
        ]),
      );
    }
  }
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.text.isEmpty) continue;
    final reveals = LyricsAnimation.reveals(
      line,
      layout.content.style.shownFor(line),
    );
    final rects = layout.unitRects(i);
    shots.add(
      SpriteShot(line.startUs, line.endUs ?? SpriteScene.openEndUs, [
        for (var u = 0; u < reveals.length && u < rects.length; u++)
          Sprite(
            piece: i,
            clip: rects[u],
            keys: [
              SpriteKey(reveals[u].startUs, atTop(i, alpha: 0)),
              SpriteKey(reveals[u].startUs + reveals[u].fadeUs, atTop(i)),
            ],
          ),
      ]),
    );
  }
  return SpriteScene(shots);
}
