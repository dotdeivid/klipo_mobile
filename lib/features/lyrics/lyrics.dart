// Optional feature module: animations over the video, starting with synced
// lyrics searched on lrclib.net ("Animación" button).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/lyrics.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/presentation/audio_picker.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import 'animation_panel.dart';
import 'lrclib_client.dart';
import 'lyrics_search_sheet.dart';
import 'lyrics_style_preview.dart';

final lyricsFeature = KlipoFeature(
  id: 'lyrics',
  editorTools: [
    EditorTool(
      id: 'animation',
      icon: Icons.animation,
      label: 'Animación',
      placements: const {EditorContext.idle: 35},
      onPressed: (context, ref, _) => addAnimation(context, ref),
    ),
  ],
);

/// One tile per lyrics style; the names stay in English.
final _lyricsOptions = [
  for (final style in LyricsStyle.values)
    AnimationOption(
      id: style.name,
      label: switch (style) {
        LyricsStyle.block => 'Block',
        LyricsStyle.typewriter => 'Typewriter',
        LyricsStyle.teleprompter => 'Teleprompter',
        LyricsStyle.wheel => 'Wheel',
      },
      preview: (_) => LyricsStylePreview(style: style),
      needsInternet: true,
    ),
];

/// Opens the animations; a lyrics style searches a song, asks for
/// its audio and adds both at the playhead, the audio in the audio row and
/// the lyrics over the same span. The lyrics follow the audio, so they are
/// synced by moving it.
Future<void> addAnimation(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final online = await ref.read(lyricsSearchProvider).reachable();
  if (!context.mounted) return;
  final option = await showEditorPanel<AnimationOption>(
    context,
    builder: (panel) => AnimationPanel(
      options: _lyricsOptions,
      online: online,
      onOffline: () =>
          showEditorMessage(context, 'Necesitás conexión a internet'),
    ),
  );
  if (option == null || !context.mounted) return;
  final match = await showEditorPanel<LyricsMatch>(
    context,
    isScrollControlled: true,
    builder: (_) => const LyricsSearchSheet(),
  );
  if (match == null || !context.mounted) return;
  showEditorMessage(context, 'Elegí el audio de "${match.track}"');
  final audios = await pickAudios(context, ref);
  if (audios == null || audios.isEmpty || !context.mounted) return;
  final audio = audios.first;
  final style = LyricsStyle.values.byName(option.id);
  final added = ref
      .read(editorProvider.notifier)
      .addAudioWithOverlay(
        audio,
        LyricsContent(
          lrc: match.lrc,
          style: style,
          font: LyricsContent.fontFor(style),
          sizeFraction: LyricsContent.sizeFor(style),
          songOffsetUs: audio.startUs,
          audioId: audio.id,
        ),
        startUs: ref.read(playbackPositionProvider),
      );
  if (added == null) {
    showEditorMessage(context, 'Mové el cursor antes del final del video.');
  }
}
