import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'export/application/overlay_renderer.dart';
import 'settings/application/editor_layout_controller.dart';
import 'settings/application/theme_mode_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  final container = ProviderContainer(
    overrides: [
      overlayRendererProvider.overrideWithValue(
        (overlay, canvasPx) => renderOverlayPng(overlay, canvasPx),
      ),
    ],
  );
  await container.read(themeModeProvider.notifier).restore();
  await container.read(editorSideLayoutProvider.notifier).restore();
  runApp(
    UncontrolledProviderScope(container: container, child: const KlipoApp()),
  );
}

/// The licenses of the bundled text fonts (assets/fonts/licenses, one file
/// per font, named after it).
Stream<LicenseEntry> _fontLicenses() async* {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  for (final asset in manifest.listAssets()) {
    if (!asset.startsWith('assets/fonts/licenses/')) continue;
    final font = asset.split('/').last.replaceAll('.txt', '');
    yield LicenseEntryWithLineBreaks([
      'font: $font',
    ], await rootBundle.loadString(asset));
  }
}
