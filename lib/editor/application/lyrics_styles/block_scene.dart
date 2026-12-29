import '../lyrics_frame.dart';
import '../lyrics_layout.dart';
import '../lyrics_scene.dart';

/// Block: each line is a block of left-aligned rows centered in the box;
/// its words (or the whole line) fade in, and it leaves with a hard cut.
/// Pauses show nothing; the waiting dots stand until the first sung line.
LyricsScene blockScene(LyricsLayout layout, int? fragmentStartUs) {
  final lines = layout.content.lines;
  final shots = <LyricsShot>[];
  if (fragmentStartUs != null) {
    final first = LyricsAnimation.firstSungAfter(lines, fragmentStartUs);
    if (first != null && first > fragmentStartUs) {
      shots.add(
        LyricsShot(fragmentStartUs, first, [
          LyricsSprite.still(LyricsPiece.waiting, const LyricsPose()),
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
      LyricsShot(line.startUs, line.endUs ?? LyricsScene.openEndUs, [
        for (var u = 0; u < reveals.length && u < rects.length; u++)
          LyricsSprite(
            piece: i,
            clip: rects[u],
            keys: [
              LyricsKey(reveals[u].startUs, const LyricsPose(alpha: 0)),
              LyricsKey(
                reveals[u].startUs + reveals[u].fadeUs,
                const LyricsPose(),
              ),
            ],
          ),
      ]),
    );
  }
  return LyricsScene(shots);
}
