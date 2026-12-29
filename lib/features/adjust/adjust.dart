// Optional feature module: color adjustments (brightness, contrast,
// saturation, temperature, vignette) of a clip, or of every clip when nothing
// is selected.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/)
// and carries a `ClipAdjust` on each clip. To remove this module: delete this
// folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'adjust_sheet.dart';

final adjustFeature = KlipoFeature(
  id: 'adjust',
  editorTools: [
    EditorTool(
      id: 'adjust',
      icon: Icons.tune,
      label: 'Ajustar',
      placements: const {EditorContext.idle: 58, EditorContext.video: 53},
      onPressed: (context, ref, c) =>
          showAdjustSheet(context, ref, c.selectedId),
    ),
  ],
);
