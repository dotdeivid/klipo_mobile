// Optional feature module: "Acerca de" button on the home screen.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=about.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'about_dialog.dart';

final aboutFeature = KlipoFeature(
  id: 'about',
  homeActions: [
    HomeAction(
      id: 'about',
      order: 100,
      builder: (context, ref) => IconButton(
        tooltip: 'Acerca de',
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const KlipoAboutDialog(),
        ),
        icon: const Icon(Icons.info_outline),
      ),
    ),
  ],
);
