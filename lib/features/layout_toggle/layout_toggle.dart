// Optional feature module: tablets in landscape can move the tools beside the video. Without it the editor always uses the bottom layout.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../settings/application/editor_layout_controller.dart';

final layoutToggleFeature = KlipoFeature(
  id: 'layout_toggle',
  // Only this feature restores the saved layout: without it, nothing ever
  // turns the side layout on.
  init: (container) =>
      container.read(editorSideLayoutProvider.notifier).restore(),
  editorAppBarActions: [
    EditorAppBarAction(
      id: 'layout_toggle',
      order: 0,
      builder: (context, ref, wide) {
        if (!wide) return null;
        final side = ref.watch(editorSideLayoutProvider);
        return IconButton(
          tooltip: side ? 'Herramientas debajo' : 'Herramientas al costado',
          icon: Icon(
            side ? Icons.view_agenda_outlined : Icons.view_sidebar_outlined,
          ),
          onPressed: () => ref.read(editorSideLayoutProvider.notifier).toggle(),
        );
      },
    ),
  ],
);
