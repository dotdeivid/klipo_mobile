// Optional feature module: animations over the video, starting with synced
// lyrics searched on lrclib.net ("Animación" button), text for a chosen
// audio: its lyrics or a plain text (through the core's `TextCreator`, when a feature provides it),
// and, on placed lyrics, "Animación" for their style and "Editar" for their
// font, weight, size, color and box.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/),
// here also the overlay kind that saves, draws and exports lyrics.
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'dart:ui' show PlatformDispatcher;

import 'application/captions.dart';
import 'application/lyrics_sync.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/feature_registry.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/audio_edits.dart';
import '../../editor/domain/clip.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../settings/application/settings_store_provider.dart';
import 'animation_panel.dart';
import 'domain/caption_languages.dart';
import 'domain/lyrics_content.dart';
import 'lyrics_overlay_kind.dart';
import 'lyrics_style_sheet.dart';
import 'lyrics_text_sheet.dart';

/// Where the language last picked for captions is kept.
const _captionLanguageKey = 'captionLanguage';

final lyricsFeature = KlipoFeature(
  id: 'lyrics',
  // Word times for lyrics that lack them, found in the background.
  // Captions a closed project left waiting are cleared when it opens.
  init: (container) async {
    container.read(lyricsSyncProvider);
    container.read(captionsProvider);
  },
  overlayKinds: [lyricsOverlayKind],
  captionCreators: [CaptionCreator(id: 'captions', add: _addCaptions)],
  editorTools: [
    EditorTool(
      id: 'animation',
      icon: Icons.animation,
      label: 'Animación',
      placements: const {EditorContext.idle: 35},
      onPressed: (context, ref, _) => addAnimation(context, ref),
    ),
    EditorTool(
      id: 'lyrics_animation',
      icon: Icons.animation,
      label: 'Animación',
      placements: const {EditorContext.overlay: 0},
      visible: (tool) => tool.overlay?.content is LyricsContent,
      onPressed: (context, ref, _) => changeSelectedLyricsStyle(context, ref),
    ),
    EditorTool(
      id: 'edit_lyrics',
      icon: Icons.edit_outlined,
      label: 'Editar',
      placements: const {EditorContext.overlay: 1},
      visible: (tool) => tool.overlay?.content is LyricsContent,
      onPressed: (context, ref, _) => editSelectedLyrics(context, ref),
    ),
    EditorTool(
      id: 'audio_text',
      icon: Icons.lyrics_outlined,
      label: 'Texto',
      placements: const {EditorContext.audio: 35},
      onPressed: (context, ref, tool) {
        if (tool.clip case final AudioClip audio?) {
          addTextToAudio(context, ref, audio);
        }
      },
    ),
    EditorTool(
      id: 'clip_text',
      icon: Icons.lyrics_outlined,
      label: 'Texto',
      // A music video brings its song: its lyrics follow the clip itself.
      placements: const {EditorContext.video: 35},
      visible: (tool) => switch (tool.clip) {
        final VisualClip clip => !clip.isImage,
        _ => false,
      },
      onPressed: (context, ref, tool) {
        final id = tool.clip?.id;
        final sound = id == null
            ? null
            : ref.read(editorProvider).project.soundOf(id);
        if (sound != null) addTextToAudio(context, ref, sound);
      },
    ),
  ],
  // Lyrics live in the text row: declared here too (the text feature's wins
  // when both are on), so they show without it.
  timelineRows: [
    TimelineRow(
      id: 'text',
      order: 20,
      kind: TimelineRowKind.text,
      icon: Icons.lyrics_outlined,
      addLabel: 'Agregar animación',
      onAdd: addAnimation,
    ),
  ],
);

/// Opens the animations panel; with a lyrics style, a song and its audio
/// chosen there, adds both at the playhead: the audio in the audio row and
/// the lyrics over the same span. The lyrics follow the audio, so they are
/// synced by moving it.
Future<void> addAnimation(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final choice = await _chooseLyrics(context, ref);
  if (choice == null || !context.mounted) return;
  final added = ref
      .read(editorProvider.notifier)
      .audios
      .addAudioWithOverlay(
        choice.audio,
        _lyricsOf(choice),
        startUs: ref.read(playbackPositionProvider),
      );
  if (added == null) {
    showEditorMessage(context, 'Mové el cursor antes del final del video.');
  }
}

/// Offers, for [audio] already on the timeline, its synced lyrics or a
/// plain text, both from where the audio starts: the lyrics last as long as
/// the audio (what passes the video's end shows dimmed, not exported); the
/// text, the default overlay length.
Future<void> addTextToAudio(
  BuildContext context,
  WidgetRef ref,
  AudioClip audio,
) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final videoUs = ref.read(editorProvider).project.durationUs;
  if (audio.timelineStartUs >= videoUs) {
    showEditorMessage(
      context,
      'Ese audio empieza después del final del video.',
    );
    return;
  }
  final textCreator = ref.read(featureRegistryProvider).textCreator;
  final kind = await showEditorPanel<_AudioText>(
    context,
    builder: (panel) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.lyrics_outlined),
            title: const Text('Letra sincronizada'),
            subtitle: const Text('Buscá la letra de la canción'),
            onTap: () => Navigator.pop(panel, _AudioText.lyrics),
          ),
          ListTile(
            leading: const Icon(Icons.closed_caption_outlined),
            title: const Text('Subtítulos automáticos'),
            subtitle: const Text('Transcribí lo que se dice en el audio'),
            onTap: () => Navigator.pop(panel, _AudioText.captions),
          ),
          if (textCreator != null)
            ListTile(
              leading: const Icon(Icons.title),
              title: const Text('Texto'),
              subtitle: const Text('Escribí o pegá un texto'),
              onTap: () => Navigator.pop(panel, _AudioText.text),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (kind == null || !context.mounted) return;
  switch (kind) {
    case _AudioText.text:
      await textCreator?.add(context, ref, startUs: audio.timelineStartUs);
    case _AudioText.captions:
      await _addCaptions(context, ref, audio);
    case _AudioText.lyrics:
      final choice = await _chooseLyrics(context, ref, audio: audio);
      if (choice == null) return;
      ref
          .read(editorProvider.notifier)
          .overlays
          .addOverlay(
            _lyricsOf(choice),
            startUs: audio.timelineStartUs,
            durationUs: audio.durationUs,
          );
  }
}

enum _AudioText { lyrics, captions, text }

/// Asks the language of what is said in [audio] (the last one picked comes
/// first, else the device's) and adds its captions, locked to it.
Future<void> _addCaptions(
  BuildContext context,
  WidgetRef ref,
  AudioClip audio,
) async {
  final settings = ref.read(settingsStoreProvider);
  final first = defaultCaptionLanguage(
    last: await settings.readString(_captionLanguageKey),
    device: PlatformDispatcher.instance.locale.languageCode,
  );
  if (!context.mounted) return;
  final language = await showEditorPanel<String>(
    context,
    builder: (panel) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(panel).height * 0.5,
        child: ListView(
          children: [
            const ListTile(title: Text('¿En qué idioma se habla?')),
            ListTile(
              leading: const Icon(Icons.check),
              title: Text(captionLanguageName(first)),
              onTap: () => Navigator.pop(panel, first),
            ),
            const Divider(),
            for (final code in captionLanguages())
              if (code != first)
                ListTile(
                  title: Text(captionLanguageName(code)),
                  onTap: () => Navigator.pop(panel, code),
                ),
          ],
        ),
      ),
    ),
  );
  if (language == null || !context.mounted) return;
  await settings.writeString(_captionLanguageKey, language);
  final notice = await ref.read(captionsProvider.notifier).add(audio, language);
  if (notice != null && context.mounted) showEditorMessage(context, notice);
}

/// Offers the animations for the selected lyrics and applies the chosen one
/// as one history step.
Future<void> changeSelectedLyricsStyle(
  BuildContext context,
  WidgetRef ref,
) async {
  final overlay = ref.read(editorProvider).selectedOverlay;
  final content = overlay?.content;
  if (overlay == null || content is! LyricsContent) return;
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final style = await showLyricsStyleSheet(context, content);
  if (style == null || style == content.style) return;
  ref
      .read(editorProvider.notifier)
      .overlays
      .updateOverlay(
        overlay.id,
        // From the overlay as it is now: word times may have landed while
        // the sheet was open.
        (o) => switch (o.content) {
          final LyricsContent now => o.copyWith(content: now.withStyle(style)),
          _ => o,
        },
      );
}

/// Opens the text panel of the selected lyrics and applies the change
/// as one history step.
Future<void> editSelectedLyrics(BuildContext context, WidgetRef ref) async {
  final overlay = ref.read(editorProvider).selectedOverlay;
  final content = overlay?.content;
  if (overlay == null || content is! LyricsContent) return;
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final edited = await showLyricsTextSheet(context, content);
  if (edited == null || edited == content) return;
  ref
      .read(editorProvider.notifier)
      .overlays
      .updateOverlay(
        overlay.id,
        // Onto the overlay as it is now: word times or captions may have
        // landed while the sheet was open (a new text replaces them; the
        // same text keeps them).
        (o) => switch (o.content) {
          final LyricsContent now => o.copyWith(
            content: now.copyWith(
              lrc: edited.lrc == content.lrc ? now.lrc : edited.lrc,
              style: edited.style,
              font: edited.font,
              weight: edited.weight,
              sizeFraction: edited.sizeFraction,
              color: edited.color,
              background: edited.background,
              clearBackground: edited.background == null,
            ),
          ),
          _ => o,
        },
      );
}

/// The animation panel (for [audio] when it is already placed).
Future<LyricsChoice?> _chooseLyrics(
  BuildContext context,
  WidgetRef ref, {
  AudioClip? audio,
}) async {
  return showEditorPanel<LyricsChoice>(
    context,
    isScrollControlled: true,
    builder: (panel) => AnimationPanel(
      audio: audio,
      onOffline: () =>
          showEditorMessage(context, 'Necesitás conexión a internet'),
    ),
  );
}

/// Lyrics of the chosen song in the chosen style, following its audio.
LyricsContent _lyricsOf(LyricsChoice choice) {
  final (:style, :match, :audio) = choice;
  return LyricsContent(
    lrc: match.lrc,
    style: style,
    font: LyricsContent.fontFor(style),
    sizeFraction: LyricsContent.sizeFor(style),
    songOffsetUs: audio.startUs.us,
    audioId: audio.id,
    // New lyrics move with their song until unlocked.
    lockedToAudio: true,
  );
}
