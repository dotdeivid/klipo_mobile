import 'dart:math' as math;

import '../domain/clip.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_clock.dart';
import '../domain/overlay.dart';

/// What a lyrics overlay shows at one time: line [lineIndex] revealed by
/// [granularity], with one opacity per unit (each word, or the whole line).
class LyricsFrame {
  const LyricsFrame({
    required this.lineIndex,
    required this.granularity,
    required this.opacities,
  });

  /// The waiting dots shown before the first sung line of the fragment.
  const LyricsFrame.waiting()
    : lineIndex = waitingIndex,
      granularity = LyricsGranularity.line,
      opacities = const [1];

  /// [lineIndex] of the waiting dots.
  static const waitingIndex = -1;

  final int lineIndex;
  final LyricsGranularity granularity;
  final List<double> opacities;

  /// Whether nothing is fading: the image stays the same until the next
  /// unit starts.
  bool get settled => opacities.every((o) => o == 0 || o == 1);

  @override
  bool operator ==(Object other) {
    if (other is! LyricsFrame ||
        other.lineIndex != lineIndex ||
        other.granularity != granularity ||
        other.opacities.length != opacities.length) {
      return false;
    }
    for (var i = 0; i < opacities.length; i++) {
      if (other.opacities[i] != opacities[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(lineIndex, granularity, Object.hashAll(opacities));
}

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
  return LyricsAnimation.at(
    content,
    clock.songAt(timelineUs),
    fragmentStartUs: clock.songAt(overlay.startUs),
  );
}

/// A unit of a line that fades in from [startUs] over [fadeUs] (song time).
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

  /// The frame of [content] at song time [songUs]; null when no line is
  /// sung then or it is a pause. Before the first line sung after
  /// [fragmentStartUs] (where the shown part of the song starts) it is the
  /// waiting dots.
  static LyricsFrame? at(
    LyricsContent content,
    int songUs, {
    int? fragmentStartUs,
  }) {
    final index = lineIndexAt(content.lines, songUs);
    if (index == null) {
      if (fragmentStartUs == null || songUs < fragmentStartUs) return null;
      final firstUs = firstSungAfter(content.lines, fragmentStartUs);
      return firstUs != null && songUs < firstUs
          ? const LyricsFrame.waiting()
          : null;
    }
    final line = content.lines[index];
    final granularity = content.style.shownFor(line);
    return LyricsFrame(
      lineIndex: index,
      granularity: granularity,
      opacities: [
        for (final reveal in reveals(line, granularity))
          _opacity(songUs, reveal),
      ],
    );
  }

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

  static double _opacity(int songUs, LyricsReveal reveal) {
    if (songUs < reveal.startUs) return 0;
    if (reveal.fadeUs == 0) return 1;
    return math.min(1, (songUs - reveal.startUs) / reveal.fadeUs);
  }
}
