// Optional feature module: speed of one clip, or of every clip when nothing is selected.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../editor/domain/clip.dart';
import '../../core/features/ui/klipo_feature.dart';
import 'speed_sheet.dart';

final speedFeature = KlipoFeature(
  id: 'speed',
  editorTools: [
    EditorTool(
      id: 'speed',
      icon: Icons.speed,
      label: 'Velocidad',
      placements: const {EditorContext.idle: 20, EditorContext.video: 50},
      // Only videos have a speed: pictures last what they are given.
      visible: (c) =>
          c.kind == EditorContext.idle ||
          (c.clip != null && !isStillImage(c.clip)),
      onPressed: (context, ref, c) =>
          showSpeedSheet(context, ref, c.selectedId),
    ),
  ],
);
