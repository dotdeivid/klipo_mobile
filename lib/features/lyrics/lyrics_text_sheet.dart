import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../editor/domain/overlay.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/text_panel.dart';
import '../../editor/presentation/widgets/text_style_controls.dart';
import '../../overlays/sprite_scene.dart';
import 'application/lyrics_frame_painter.dart';
import 'application/lyrics_layout.dart';
import 'application/styles/lyrics_styles.dart';
import 'domain/lyric_line.dart';
import 'domain/lyrics_content.dart';
import 'domain/lyrics_style.dart';

/// The text panel for placed lyrics [initial]: the same panel as a text's,
/// without the field to write (the words are the song's), and their first
/// sung lines playing in its box. Returns the edited lyrics, or null when
/// dismissed.
Future<LyricsContent?> showLyricsTextSheet(
  BuildContext context,
  LyricsContent initial,
) {
  LyricsContent styled(TextLook look) => initial.copyWith(
    font: look.font,
    weight: look.weight,
    sizeFraction: look.sizeFraction,
    color: look.color,
    background: look.background,
    clearBackground: look.background == null,
  );
  return showEditorPanel<LyricsContent>(
    context,
    isScrollControlled: true,
    builder: (panel) => TextPanel(
      title: 'Editar letra',
      initial: (
        font: initial.font,
        weight: initial.weight,
        sizeFraction: initial.sizeFraction,
        color: initial.color,
        background: initial.background,
      ),
      // A margin, so the box's rounded corners do not cut the words.
      preview: (look) => Padding(
        padding: const EdgeInsets.all(6),
        child: LyricsPanelPreview(content: styled(look)),
      ),
      onDone: (look) => Navigator.pop(panel, styled(look)),
    ),
  );
}

/// [content]'s first sung line, still and whole, laid out as wide as the
/// panel's box allows and grown to fill it, so the font, weight and colors
/// show well. It works for any style and song: it shows the frame where the
/// line is complete. The overlay keeps its style's width.
class LyricsPanelPreview extends StatefulWidget {
  const LyricsPanelPreview({required this.content, super.key});

  final LyricsContent content;

  /// The lines of [lrc] up to its first sung one, and the time of the line
  /// after it (its end), as LRC.
  static String openingOf(String lrc) {
    final kept = <String>[];
    for (final line in lrc.split('\n')) {
      if (kept.any(_sung)) {
        // Only the next line's time: where the kept one ends.
        final time = RegExp(r'^\s*\[\d+:\d+(?:[.:]\d+)?\]').stringMatch(line);
        if (time != null) kept.add(time);
        break;
      }
      kept.add(line);
    }
    return kept.join('\n');
  }

  static bool _sung(String line) =>
      line.replaceAll(RegExp(r'\[[^\]]*\]|<[^>]*>'), '').trim().isNotEmpty;

  /// When [line] is shown whole: after its last word has come in, just
  /// before it ends.
  static int wholeAt(LyricLine line) {
    final lastUs = line.words.lastOrNull?.startUs ?? line.startUs;
    final endUs = line.endUs ?? lastUs + 3000000;
    return math.max(line.startUs, math.min(lastUs + 600000, endUs - 50000));
  }

  /// The box widths, in ems, the preview tries: the one whose words show
  /// largest in the box wins (narrow stacks the words, wide spreads them).
  static const widthsEms = [11.0, 15.0, 20.0, 26.0, 33.0, 40.0];

  @override
  State<LyricsPanelPreview> createState() => _LyricsPanelPreviewState();
}

typedef _Shown = ({LyricsLayout layout, SpriteFrame frame, Rect ink});

class _LyricsPanelPreviewState extends State<LyricsPanelPreview> {
  /// What is drawn for [_key]: rebuilt only when the look or the box
  /// changes. The size is not part of it: the preview always lays out at the
  /// reference size and is scaled to its box, so a size change draws the same.
  (String, LyricsStyle, OverlayFont, OverlayWeight, int, int?, double)? _key;
  _Shown? _shown;

  @override
  void dispose() {
    _shown?.layout.dispose();
    super.dispose();
  }

  /// The layout, among [LyricsPanelPreview.widthsEms], whose whole line
  /// draws largest in a box of [aspect] (width / height); null without a
  /// sung line.
  _Shown? _shownFor(double aspect) {
    final content = widget.content;
    final key = (
      content.lrc,
      content.style,
      content.font,
      content.weight,
      content.color,
      content.background,
      aspect,
    );
    if (key == _key) return _shown;
    _shown?.layout.dispose();
    _key = key;
    // Captions still being heard show a sample, so their style can be seen.
    final opening = widget.content.copyWith(
      lrc: widget.content.lrc.isEmpty
          ? '[00:00.00]Subtítulos'
          : LyricsPanelPreview.openingOf(widget.content.lrc),
    );
    final line = opening.lines.where((l) => l.text.isNotEmpty).firstOrNull;
    _Shown? best;
    var bestScale = 0.0;
    for (final widthEms in LyricsPanelPreview.widthsEms) {
      final layout = LyricsLayout(opening, widthEms: widthEms);
      final frame = line == null
          ? null
          : lyricsSceneFor(
              layout,
              line.startUs,
            ).frameAt(LyricsPanelPreview.wholeAt(line));
      if (frame == null) {
        layout.dispose();
        continue;
      }
      final ink = inkOf(layout, frame);
      if (!(ink.width > 0 && ink.height > 0)) {
        layout.dispose();
        continue;
      }
      // The scale that fits the ink in a box of height 1.
      final scale = math.min(aspect / ink.width, 1 / ink.height);
      if (scale > bestScale) {
        best?.layout.dispose();
        best = (layout: layout, frame: frame, ink: ink);
        bestScale = scale;
      } else {
        layout.dispose();
      }
    }
    return _shown = best;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (!(box.maxWidth > 0 && box.maxHeight > 0)) {
        return const SizedBox.shrink();
      }
      final shown = _shownFor(box.maxWidth / box.maxHeight);
      if (shown == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          child: CustomPaint(size: shown.ink.size, painter: _Painter(shown)),
        ),
      );
    },
  );
}

/// Where [frame]'s sprites draw, at the reference size: what the preview
/// shows, so the box's empty part (the room of a taller line, the side
/// margins) is left out.
Rect inkOf(LyricsLayout layout, SpriteFrame frame) {
  final box = layout.size;
  Rect? ink;
  for (final sprite in frame.sprites) {
    final piece = layout.pieceSize(sprite.piece);
    final pose = sprite.pose;
    // A whole piece spans the box's width: its words show where it draws.
    final words = [...layout.unitRects(sprite.piece).expand((u) => u)];
    final shown = sprite.clip.isNotEmpty
        ? sprite.clip
        : words.isNotEmpty
        ? words
        : [const Rect.fromLTRB(0, 0, 1, 1)];
    for (final r in shown) {
      Offset at(double fx, double fy) => Offset(
        pose.cx * box.width + (fx - 0.5) * piece.width * pose.sx,
        pose.cy * box.height + (fy - 0.5) * piece.height * pose.sy,
      );
      final rect = Rect.fromPoints(at(r.left, r.top), at(r.right, r.bottom));
      ink = ink?.expandToInclude(rect) ?? rect;
    }
  }
  return (ink ?? Offset.zero & box).intersect(Offset.zero & box);
}

class _Painter extends CustomPainter {
  const _Painter(this.shown);

  final _Shown shown;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-shown.ink.left, -shown.ink.top);
    paintLyricsFrame(
      canvas,
      shown.layout,
      shown.frame,
      LyricsLayout.referenceFontSize,
    );
  }

  @override
  bool shouldRepaint(_Painter old) => old.shown != shown;
}
