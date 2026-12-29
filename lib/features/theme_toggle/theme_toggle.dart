// Optional feature module: light/dark switch on the home screen. Without it the app keeps the saved theme.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../settings/application/theme_mode_controller.dart';

final themeToggleFeature = KlipoFeature(
  id: 'theme_toggle',
  homeActions: [
    HomeAction(
      id: 'theme_toggle',
      order: 0,
      builder: (context, ref) {
        final dark = ref.watch(themeModeProvider) == ThemeMode.dark;
        return IconButton(
          tooltip: dark ? 'Tema claro' : 'Tema oscuro',
          onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
          icon: Icon(
            dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          ),
        );
      },
    ),
  ],
);
