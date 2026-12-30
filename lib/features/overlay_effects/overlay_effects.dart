// Optional feature module: entry and exit effects of texts and pictures.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'overlay_effects_sheet.dart';

final overlayEffectsFeature = KlipoFeature(
  id: 'overlay_effects',
  editorTools: [
    EditorTool(
      id: 'overlay_effects',
      icon: Icons.gradient,
      label: 'Efectos',
      placements: const {
        EditorContext.textOverlay: 25,
        EditorContext.imageOverlay: 25,
      },
      onPressed: (context, ref, c) =>
          showOverlayEffectsSheet(context, ref, c.selectedId!),
    ),
  ],
);
