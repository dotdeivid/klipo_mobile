import 'dart:math' as math;

import '../../editor/application/lyrics_frame.dart';
import '../../editor/application/lyrics_layout.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/lyrics_clock.dart';
import '../../editor/domain/overlay.dart';
import '../../engine/engine_ports.dart';
import 'overlay_renderer.dart';

/// The lines of lyrics [overlay] the export shows, in timeline time (see
/// [LyricsClock], with the project's [audios]): each
/// one rendered whole by [render] at [fontSize], with the rects and fade
/// times of its units (see [LyricsAnimation]). Lines outside the overlay's
/// range and pauses are left out; the rest are cut to the range.
Future<List<LyricsLineMessage>> lyricsLineMessages(
  Overlay overlay,
  LyricsContent content,
  double fontSize,
  LyricsLineRenderer render,
  List<Clip> audios,
) async {
  final layout = LyricsLayout.of(content);
  final toTimeline = LyricsClock.of(overlay, content, audios).timelineAt;
  final messages = <LyricsLineMessage>[];
  for (var i = 0; i < content.lines.length; i++) {
    final line = content.lines[i];
    if (line.text.isEmpty) continue;
    final startUs = math.max(overlay.startUs, toTimeline(line.startUs));
    final endUs = math.min(
      overlay.endUs,
      line.endUs == null ? overlay.endUs : toTimeline(line.endUs!),
    );
    if (endUs <= startUs) continue;
    final reveals = LyricsAnimation.reveals(line, content.style.shownFor(line));
    final rects = layout.unitRects(i);
    messages.add(
      LyricsLineMessage(
        png: await render(content, i, fontSize),
        startUs: startUs,
        endUs: endUs,
        units: [
          for (var u = 0; u < reveals.length; u++)
            LyricsUnitMessage(
              startUs: toTimeline(reveals[u].startUs),
              fadeUs: reveals[u].fadeUs,
              rects: [
                for (final rect in rects[u]) ...[
                  rect.left,
                  rect.top,
                  rect.right,
                  rect.bottom,
                ],
              ],
            ),
        ],
      ),
    );
  }
  return messages;
}
