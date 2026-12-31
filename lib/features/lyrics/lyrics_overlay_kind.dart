import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/contracts/overlay_content_codec.dart';
import '../../core/features/contracts/overlay_export.dart';
import '../../core/features/ui/overlay_kind.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/overlay.dart';
import 'application/captions.dart';
import 'application/lyrics_caches.dart';
import 'application/lyrics_frame.dart';
import 'application/lyrics_frame_painter.dart';
import 'application/lyrics_sync.dart';
import 'domain/lyrics_content.dart';
import 'domain/lyrics_style.dart';
import 'export/lyrics_export.dart';
import 'export/lyrics_piece_renderer.dart';

/// How [LyricsContent] is saved: the `type: lyrics` overlays of the project
/// files.
final lyricsCodec = OverlayContentCodec<LyricsContent>(
  type: 'lyrics',
  decode: (json) => LyricsContent(
    lrc: json['lrc'] as String,
    style: LyricsStyle.values.firstWhere(
      (style) => style.name == json['style'],
      orElse: () => LyricsStyle.block,
    ),
    font: OverlayFont.values.firstWhere(
      (font) => font.name == json['font'],
      orElse: () => OverlayFont.sansSerif,
    ),
    // Older projects have none: they take their style's.
    weight: OverlayWeight.values
        .where((weight) => weight.name == json['weight'])
        .firstOrNull,
    sizeFraction: (json['sizeFraction'] as num).toDouble(),
    color: json['color'] as int,
    background: json['background'] as int?,
    songOffsetUs: json['songOffsetUs'] as int,
    audioId: json['audioId'] as String?,
    alignedLrc: json['alignedLrc'] as String?,
    // Absent in projects saved before locking existed: unlocked.
    lockedToAudio: json['lockedToAudio'] as bool? ?? false,
  ),
  encode: (content) => {
    'lrc': content.lrc,
    'style': content.style.name,
    'font': content.font.name,
    'weight': content.weight.name,
    'sizeFraction': content.sizeFraction,
    'color': content.color,
    'background': ?content.background,
    'songOffsetUs': content.songOffsetUs,
    'audioId': ?content.audioId,
    'alignedLrc': ?content.alignedLrc,
    if (content.lockedToAudio) 'lockedToAudio': true,
  },
);

/// What the core needs to save, measure, draw, label and export lyrics.
final lyricsOverlayKind = OverlayKind<LyricsContent>(
  codec: lyricsCodec,
  icon: Icons.lyrics_outlined,
  splitMessage: 'Mové el cursor dentro de la letra para dividirla.',
  chipLabel: _chipLabel,
  chipBadge: (context, content) => _SyncBadge(content),
  measure: (content, canvas, scale, caches) =>
      LyricsCaches.of(caches)
          .layoutOf(content)
          .sizeAt(content.sizeFraction * canvas.height * scale),
  preview: (context, args) => CustomPaint(
    size: args.size,
    painter: LyricsOverlayPainter(
      args.content,
      lyricsFrameAt(
        LyricsCaches.of(args.caches),
        args.overlay,
        args.content,
        args.positionUs,
        args.audios,
      ),
      args.content.sizeFraction * args.canvas.height * args.scale,
      LyricsCaches.of(args.caches),
    ),
  ),
  exporter: (ref) {
    final render = ref.read(lyricsRendererProvider);
    return FunctionOverlayExporter<LyricsContent>((args) async {
      final content = args.content;
      final fontSize = content.sizeFraction * args.canvasPx.height;
      final scene = await lyricsSceneExport(
        args.caches,
        args.overlay,
        content,
        fontSize,
        render,
        args.audios,
      );
      if (scene == null) return null;
      return OverlayExport(
        scene: scene,
        baseWidthFraction:
            LyricsCaches.of(args.caches)
                .layoutOf(content)
                .sizeAt(fontSize)
                .width /
            args.canvasPx.width,
      );
    });
  },
);

/// "Letra" and its first sung line.
String _chipLabel(LyricsContent content) {
  for (final line in content.lines) {
    if (line.text.isNotEmpty) return 'Letra · ${line.text}';
  }
  return 'Letra';
}

/// "Sincronizando…" while the words of these lyrics are being timed;
/// "Transcribiendo…" while captions still wait for their words.
class _SyncBadge extends ConsumerWidget {
  const _SyncBadge(this.content);

  final LyricsContent content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keyed by lyrics and song: the same text on another song, or already
    // synced, is not syncing.
    final key = ref.watch(
      editorProvider.select((s) => lyricsSyncKeyOf(s.project, content)),
    );
    final syncing =
        key != null &&
        ref.watch(lyricsSyncProvider.select((s) => s.contains(key)));
    final audioId = content.audioId;
    final transcribing =
        content.lrc.isEmpty &&
        audioId != null &&
        ref.watch(captionsProvider.select((s) => s.contains(audioId)));
    if (!syncing && !transcribing) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.onSecondaryContainer;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 9,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: color),
        ),
        const SizedBox(width: 4),
        Text(
          transcribing ? 'Transcribiendo…' : 'Sincronizando…',
          style: TextStyle(fontSize: 11, color: color),
        ),
      ],
    );
  }
}
