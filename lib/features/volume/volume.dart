// Optional feature module: volume of a clip or audio (the timeline mute button stays in the core).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../editor/domain/clip.dart';
import '../../core/features/ui/klipo_feature.dart';
import 'volume_sheet.dart';

final volumeFeature = KlipoFeature(
  id: 'volume',
  editorTools: [
    EditorTool(
      id: 'volume',
      icon: Icons.volume_up_outlined,
      // A silent clip shows the muted speaker.
      iconFor: (c) => c.clip?.volume == 0
          ? Icons.volume_off_outlined
          : Icons.volume_up_outlined,
      label: 'Volumen',
      placements: const {EditorContext.video: 40, EditorContext.audio: 40},
      // Pictures have no sound.
      visible: (c) => !isStillImage(c.clip),
      onPressed: (context, ref, c) =>
          showVolumeSheet(context, ref, c.selectedId!),
    ),
  ],
);
