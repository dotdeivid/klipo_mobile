import 'dart:math' as math;

import '../domain/clip.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_clock.dart';
import '../domain/overlay.dart';
import 'lyrics_scene.dart';
import 'lyrics_styles/lyrics_styles.dart';

export 'lyrics_scene.dart' show LyricsFrame;

/// The frame of lyrics [overlay] at timeline [timelineUs], with the song
/// time its [LyricsClock] gives among the project's [audios]; the fragment
/// starts at the overlay's start.
LyricsFrame? lyricsFrameAt(
  Overlay overlay,
  LyricsContent content,
  int timelineUs,
  List<Clip> audios,
) {
  final clock = LyricsClock.of(overlay, content, audios);
  return lyricsSceneOf(
    content,
    clock.songAt(overlay.startUs),
  ).frameAt(clock.songAt(timelineUs));
}

typedef LyricsReveal = ({int startUs, int fadeUs});

/// The timing of lyrics animations, shared by the preview and the export.
abstract final class LyricsAnimation {
  /// Fade of a whole line; shorter when the next one starts sooner.
  static const fadeUs = 150000;

  /// A word fades in [wordFadePerCharUs] per letter, between
  /// [minWordFadeUs] and [maxWordFadeUs] ("SE" quick, "SEPTIEMBRE" slow),
  /// and never past the next word.
  static const wordFadePerCharUs = 40000;
  static const minWordFadeUs = 60000;
  static const maxWordFadeUs = 400000;

  /// The line of [lines] sung at [songUs], unless none is or it is a pause.
  static int? lineIndexAt(List<LyricLine> lines, int songUs) {
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (lines[mid].startUs <= songUs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0) return null;
    final line = lines[index];
    final ended = line.endUs != null && songUs >= line.endUs!;
    return ended || line.text.isEmpty ? null : index;
  }

  /// Start of the first line with text that starts at or after
  /// [fragmentStartUs], unless one is already being sung then.
  static int? firstSungAfter(List<LyricLine> lines, int fragmentStartUs) {
    if (lineIndexAt(lines, fragmentStartUs) != null) return null;
    for (final line in lines) {
      if (line.startUs >= fragmentStartUs && line.text.isNotEmpty) {
        return line.startUs;
      }
    }
    return null;
  }

  /// When each unit of [line] fades in: each word (words sharing a time
  /// fade together) or the whole line.
  static List<LyricsReveal> reveals(
    LyricLine line,
    LyricsGranularity granularity,
  ) {
    if (granularity == LyricsGranularity.line) {
      return [(startUs: line.startUs, fadeUs: _fade(line.startUs, line.endUs))];
    }
    final words = line.words;
    return [
      for (var i = 0; i < words.length; i++)
        (
          startUs: words[i].startUs,
          fadeUs: _fade(
            words[i].startUs,
            _nextStart(words, i) ?? line.endUs,
            longest: (words[i].text.length * wordFadePerCharUs).clamp(
              minWordFadeUs,
              maxWordFadeUs,
            ),
          ),
        ),
    ];
  }

  static int? _nextStart(List<LyricWord> words, int index) {
    for (var i = index + 1; i < words.length; i++) {
      if (words[i].startUs > words[index].startUs) return words[i].startUs;
    }
    return null;
  }

  static int _fade(int startUs, int? nextUs, {int longest = fadeUs}) =>
      nextUs == null
      ? longest
      : math.max(0, math.min(longest, nextUs - startUs));
}
