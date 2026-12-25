import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'export/application/overlay_renderer.dart';
import 'settings/application/theme_mode_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer(
    overrides: [
      overlayRendererProvider.overrideWithValue(
        (overlay, canvasPx) => renderOverlayPng(overlay, canvasPx),
      ),
    ],
  );
  await container.read(themeModeProvider.notifier).restore();
  runApp(
    UncontrolledProviderScope(container: container, child: const KlipoApp()),
  );
}
