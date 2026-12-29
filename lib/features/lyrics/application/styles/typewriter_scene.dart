import 'dart:math' as math;
import 'dart:ui';

import '../../../../overlays/sprite_scene.dart';
import '../../domain/lyric_line.dart';
import '../../domain/lyrics_style.dart';
import '../lyrics_layout.dart';
import '../lyrics_piece.dart';
import 'scene_helpers.dart';

/// Longest a letter takes to type: the letters of a word spread evenly up
/// to the next word, but no slower than this.
const typewriterLetterUs = 170000;

/// Typewriter: lines typed letter by letter (whole, without word timing)
/// down a page, a blinking block cursor after the last letter. A line that
/// does not fit clears the page. The last state stays through pauses.
SpriteScene typewriterScene(LyricsLayout layout, int? fragmentStartUs) {
  final content = layout.content;
  final items = sungItems(content.lines, fragmentStartUs);
  final box = layout.size;
  final cursor = layout.pieceSize(LyricsPiece.cursor);
  const blink = SpriteBlink(periodUs: 1000000, offUs: 150000);

  SpritePose placed(int piece, double top) =>
      SpritePose(cy: (top + layout.pieceSize(piece).height / 2) / box.height);
  SpritePose cursorAt(Offset caret) => SpritePose(
    cx: (caret.dx + cursor.width / 2) / box.width,
    cy: (caret.dy + cursor.height / 2) / box.height,
  );

  final shots = <SpriteShot>[];
  final page = <({int piece, double top})>[];
  var rowsUsed = 0;
  for (var k = 0; k < items.length; k++) {
    final piece = items[k].piece;
    final startUs = items[k].startUs;
    final endUs = k + 1 < items.length
        ? items[k + 1].startUs
        : SpriteScene.openEndUs;
    final rows = math.max(
      1,
      (layout.pieceSize(piece).height / layout.rowHeight).round(),
    );
    if (page.isNotEmpty && rowsUsed + rows > LyricsLayout.typewriterRows) {
      page.clear();
      rowsUsed = 0;
    }
    final top = rowsUsed * layout.rowHeight;
    final pose = placed(piece, top);
    Offset caret(int unit) => layout.caretAfter(piece, unit).translate(0, top);

    final sprites = [
      for (final shown in page)
        Sprite.still(shown.piece, placed(shown.piece, shown.top)),
    ];
    final units = layout.unitRects(piece);
    final times = piece >= 0
        ? _letterTimes(
            content.lines[piece],
            content.style,
            layout.wordStarts(piece),
          )
        : null;
    final cursorKeys = <SpriteKey>[];
    if (times == null) {
      sprites.add(Sprite.still(piece, pose));
      cursorKeys.add(SpriteKey(startUs, cursorAt(caret(units.length - 1))));
    } else {
      cursorKeys.add(SpriteKey(startUs, cursorAt(caret(-1))));
      for (var c = 0; c < units.length && c < times.length; c++) {
        final at = math.max(startUs, times[c]);
        sprites.add(
          Sprite(
            piece: piece,
            clip: units[c],
            keys: [
              SpriteKey(startUs, pose.copyWith(alpha: 0)),
              SpriteKey(at, pose, hold: true),
            ],
          ),
        );
        cursorKeys.add(SpriteKey(at, cursorAt(caret(c)), hold: true));
      }
    }
    sprites.add(
      Sprite(piece: LyricsPiece.cursor, keys: cursorKeys, blink: blink),
    );
    shots.add(SpriteShot(startUs, endUs, sprites));
    page.add((piece: piece, top: top));
    rowsUsed += rows;
  }
  return SpriteScene(shots);
}

/// When each letter of [line] is typed; null when the line has no word
/// timing and is shown whole. [wordStarts] holds each word's first letter.
List<int>? _letterTimes(
  LyricLine line,
  LyricsStyle style,
  List<int> wordStarts,
) {
  if (style.shownFor(line) != LyricsGranularity.word) return null;
  final words = line.words;
  final times = <int>[];
  // Words that share a start type one after another in one window, up to
  // the next later word, so letters always come in order.
  var w = 0;
  while (w < words.length && w + 1 < wordStarts.length) {
    final startUs = words[w].startUs;
    var last = w;
    while (last + 1 < words.length && words[last + 1].startUs == startUs) {
      last++;
    }
    final letters =
        wordStarts[math.min(last + 1, wordStarts.length - 1)] - wordStarts[w];
    final next = last + 1 < words.length ? words[last + 1].startUs : line.endUs;
    final longest = letters * typewriterLetterUs;
    final window = next == null ? longest : math.min(longest, next - startUs);
    for (var j = 0; j < letters; j++) {
      times.add(startUs + window * j ~/ letters);
    }
    w = last + 1;
  }
  return times;
}
