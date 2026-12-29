// Optional feature module: freeze the frame under the playhead as a picture.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/domain/clip.dart';
import '../../app/failure_messages.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../engine/engine_providers.dart';
import '../../export/domain/export_failure.dart';

final freezeFeature = KlipoFeature(
  id: 'freeze',
  editorTools: [
    EditorTool(
      id: 'freeze',
      icon: Icons.ac_unit,
      label: 'Congelar',
      placements: const {EditorContext.idle: 65, EditorContext.video: 5},
      // A picture has no frame to hold.
      visible: (c) =>
          c.kind == EditorContext.idle ||
          (c.clip != null && !isStillImage(c.clip)),
      onPressed: (context, ref, _) => freezeAtPlayhead(context, ref),
    ),
  ],
);

/// Whether a freeze is running, so a second tap does not start another. It
/// lives with the app's providers, not in a global, so each session (and
/// test) has its own.
class FreezeLock extends Notifier<bool> {
  @override
  bool build() => false;

  /// Takes the lock; false when a freeze already holds it.
  bool tryAcquire() {
    if (state) return false;
    state = true;
    return true;
  }

  void release() {
    // The session may be gone by the time the freeze ends.
    if (ref.mounted) state = false;
  }
}

final freezeLockProvider = NotifierProvider<FreezeLock, bool>(FreezeLock.new);

/// Saves the frame under the playhead and inserts it as a picture.
Future<void> freezeAtPlayhead(BuildContext context, WidgetRef ref) async {
  final lock = ref.read(freezeLockProvider.notifier);
  if (!lock.tryAcquire()) return;
  try {
    await ref.read(playbackProvider.notifier).pause();
    final project = ref.read(editorProvider).project;
    final location = project.locate(ref.read(playbackPositionProvider));
    final clip = location == null ? null : project.clips[location.clipIndex];
    if (clip == null || clip.isImage) {
      if (context.mounted) {
        showEditorMessage(
          context,
          'Mové el cursor sobre un video para congelar.',
        );
      }
      return;
    }
    // Stay inside the clip: its end is not a frame.
    final sourceUs = (clip.startUs + clip.sourceOffset(location!.offsetUs)).min(
      clip.startUs.max(clip.endUs - lastFrameMargin),
    );
    final frameUri = await ref
        .read(frameSaverProvider)
        .extractFrame(clip.sourceUri, sourceUs.us);
    ref
        .read(editorProvider.notifier)
        .clips
        .freezeFrame(SourcePoint(clip.id, sourceUs), frameUri);
  } on EngineFailure catch (failure) {
    if (context.mounted) showEditorMessage(context, failureMessage(failure));
  } finally {
    lock.release();
  }
}
