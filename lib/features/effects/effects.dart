// Optional feature module: fades, zooms and speed ramps of a clip.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'fade_sheet.dart';

final effectsFeature = KlipoFeature(
  id: 'effects',
  editorTools: [
    EditorTool(
      id: 'effects',
      icon: Icons.gradient,
      label: 'Efectos',
      placements: const {EditorContext.video: 60, EditorContext.audio: 60},
      onPressed: (context, ref, c) =>
          showFadeSheet(context, ref, c.selectedId!),
    ),
  ],
);
