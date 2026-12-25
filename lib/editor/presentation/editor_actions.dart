import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../application/audio_import.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../application/text_draft_controller.dart';
import '../application/video_import.dart';
import '../domain/clip.dart';
import '../domain/overlay.dart';
import 'widgets/editor_panel.dart';
import 'widgets/text_overlay_sheet.dart';
import '../../export/domain/export_failure.dart';

/// Picks videos and adds them at the end of the timeline.
Future<void> addVideos(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  try {
    final imported = await ref.read(videoImporterProvider).pickMany();
    if (imported == null) return;
    ref.read(editorProvider.notifier).append(imported.clips);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}

/// Lets the user pick a file that takes the place of the selected clip or
/// audio, keeping its edits: to relink a file that was moved or deleted,
/// or to swap it. A clip takes a video or picture; an audio, a sound file or
/// the sound of a video.
Future<void> replaceSelectedClip(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  if (ref.read(editorProvider).audioSelected) {
    final audios = await _pickAudios(context, ref);
    if (audios == null || audios.isEmpty) return;
    ref.read(editorProvider.notifier).replaceSelected(audios.first);
    return;
  }
  try {
    final imported = await ref.read(videoImporterProvider).pickOne();
    if (imported == null || imported.clips.isEmpty) return;
    ref.read(editorProvider.notifier).replaceSelected(imported.clips.first);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}

enum _AudioSource { file, video }

/// Lets the user import audio files or take the sound of a video, and adds
/// them after the last audio.
Future<void> addAudio(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final audios = await _pickAudios(context, ref);
  if (audios == null) return;
  ref.read(editorProvider.notifier).appendAudios(audios);
}

/// Asks whether to import audio files or take the sound of a video, and
/// returns the chosen audios; null when the user cancels or it fails (the
/// failure is shown).
Future<List<Clip>?> _pickAudios(BuildContext context, WidgetRef ref) async {
  final source = await showEditorPanel<_AudioSource>(
    context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.library_music_outlined),
            title: const Text('Importar audio'),
            subtitle: const Text('Música o sonidos de tus archivos'),
            onTap: () => Navigator.pop(context, _AudioSource.file),
          ),
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: const Text('Extraer de un video'),
            subtitle: const Text('Usá solo el sonido de un video'),
            onTap: () => Navigator.pop(context, _AudioSource.video),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return null;
  final importer = ref.read(audioImporterProvider);
  try {
    return switch (source) {
      _AudioSource.file => await importer.pickFiles(),
      _AudioSource.video => switch (await importer.extractFromVideo()) {
        final audio? => [audio],
        null => null,
      },
    };
  } on EngineFailure catch (failure) {
    if (!context.mounted) return null;
    showEditorMessage(
      context,
      failure.kind == EngineFailureKind.noAudio
          ? 'Ese archivo no tiene sonido.'
          : failureMessage(failure),
    );
    return null;
  }
}

/// Asks for a text and adds it, centered, at the playhead.
Future<void> addTextOverlay(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final draft = ref.read(textDraftProvider.notifier);
  final TextContent? content;
  try {
    content = await showTextOverlaySheet(
      context,
      onChanged: (c) => draft.show(TextDraft(null, c)),
    );
  } finally {
    draft.clear();
  }
  if (content == null) return;
  ref
      .read(editorProvider.notifier)
      .addOverlay(content, startUs: ref.read(playbackPositionProvider));
}

/// Picks a picture and adds it, centered, at the playhead.
Future<void> addImageOverlay(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  try {
    final imported = await ref.read(videoImporterProvider).pickOne();
    if (imported == null || imported.clips.isEmpty) return;
    final picture = imported.clips.first;
    if (!picture.isImage) {
      if (!context.mounted) return;
      showEditorMessage(context, 'Elegí una imagen, no un video.');
      return;
    }
    ref
        .read(editorProvider.notifier)
        .addOverlay(
          ImageContent(
            sourceUri: picture.sourceUri,
            aspectRatio: picture.sourceAspectRatio,
          ),
          startUs: ref.read(playbackPositionProvider),
        );
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}

/// Reopens the text sheet on the selected text and applies the change as one
/// history step.
Future<void> editSelectedText(BuildContext context, WidgetRef ref) async {
  final overlay = ref.read(editorProvider).selectedOverlay;
  final content = overlay?.content;
  if (overlay == null || content is! TextContent) return;
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final draft = ref.read(textDraftProvider.notifier);
  final TextContent? edited;
  try {
    edited = await showTextOverlaySheet(
      context,
      initial: content,
      onChanged: (c) => draft.show(TextDraft(overlay.id, c)),
    );
  } finally {
    draft.clear();
  }
  if (edited == null) return;
  ref
      .read(editorProvider.notifier)
      .updateOverlay(overlay.id, (o) => o.copyWith(content: edited));
}

/// Replaces the current snack bar with [message].
void showEditorMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(editorSnackBar(message));
}

/// Bottom margin that keeps a floating snack bar above the [EditToolbar] in
/// both layouts, so the tools stay usable while it shows.
const double editorSnackBarBottomMargin = 96;

/// A floating snack bar that clears the editor toolbar.
SnackBar editorSnackBar(String message) => SnackBar(
  content: Text(message),
  behavior: SnackBarBehavior.floating,
  margin: const EdgeInsets.fromLTRB(16, 0, 16, editorSnackBarBottomMargin),
);
