// Optional feature module: duplicate the selected clip, audio or overlay.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';

final duplicateFeature = KlipoFeature(
  id: 'duplicate',
  editorTools: [
    EditorTool(
      id: 'duplicate',
      icon: Icons.library_add_outlined,
      label: 'Duplicar',
      placements: const {
        EditorContext.video: 10,
        EditorContext.audio: 10,
        EditorContext.textOverlay: 20,
        EditorContext.imageOverlay: 20,
        EditorContext.overlay: 20,
      },
      onPressed: (context, ref, _) =>
          ref.read(editorProvider.notifier).clips.duplicateSelected(),
    ),
  ],
);
