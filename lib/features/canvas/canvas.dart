// Optional feature module: change the canvas format of the open project (the new-project picker stays in the core).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'canvas_format_sheet.dart';

final canvasFeature = KlipoFeature(
  id: 'canvas',
  editorTools: [
    EditorTool(
      id: 'canvas',
      icon: Icons.aspect_ratio,
      label: 'Lienzo',
      placements: const {EditorContext.idle: 50},
      onPressed: (context, ref, _) => showCanvasFormatSheet(context, ref),
    ),
  ],
);
