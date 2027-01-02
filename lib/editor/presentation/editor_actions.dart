import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../application/video_import.dart';
import '../../export/domain/export_failure.dart';

/// Picks videos and adds them at the end of the timeline.
Future<void> addVideos(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  try {
    final imported = await ref.read(videoImporterProvider).pickMany();
    if (imported == null || !context.mounted) return;
    ref.read(editorProvider.notifier).clips.append(imported.clips);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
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
