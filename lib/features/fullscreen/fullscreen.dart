// Optional feature module: fullscreen preview, a button of the transport bar.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'fullscreen_preview.dart';

final fullscreenFeature = KlipoFeature(
  id: 'fullscreen',
  transportActions: [
    TransportAction(
      id: 'fullscreen',
      order: 0,
      builder: (context, ref) => IconButton(
        tooltip: 'Pantalla completa',
        onPressed: () => openFullscreenPreview(context),
        icon: const Icon(Icons.fullscreen_rounded),
      ),
    ),
  ],
);
