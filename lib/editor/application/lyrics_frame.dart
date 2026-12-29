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
/// time its [LyricsClock] gives among the project's [audios].
LyricsFrame? lyricsFrameAt(
  Overlay overlay,
  LyricsContent content,
  int timelineUs,
  List<Clip> audios,
) => LyricsAnimation.at(
  content,
  LyricsClock.of(overlay, content, audios).songAt(timelineUs),
);

/// A unit of a line that fades in from [startUs] over [fadeUs] (song time).
typedef LyricsReveal = ({int startUs, int fadeUs});

/// The timing of lyrics animations, shared by the preview and the export.
abstract final class LyricsAnimation {
  /// Longest fade of a unit; shorter when the next one starts sooner.
  static const fadeUs = 150000;

  /// The frame of [content] at song time [songUs]; null when no line is
  /// sung then or it is a pause.
  static LyricsFrame? at(LyricsContent content, int songUs) {
    final index = lineIndexAt(content.lines, songUs);
    if (index == null) return null;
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
          fadeUs: _fade(words[i].startUs, _nextStart(words, i) ?? line.endUs),
        ),
    ];
  }

  static int? _nextStart(List<LyricWord> words, int index) {
    for (var i = index + 1; i < words.length; i++) {
      if (words[i].startUs > words[index].startUs) return words[i].startUs;
    }
    return null;
  }

  static int _fade(int startUs, int? nextUs) =>
      nextUs == null ? fadeUs : math.max(0, math.min(fadeUs, nextUs - startUs));

  static double _opacity(int songUs, LyricsReveal reveal) {
    if (songUs < reveal.startUs) return 0;
    if (reveal.fadeUs == 0) return 1;
    return math.min(1, (songUs - reveal.startUs) / reveal.fadeUs);
  }
}
