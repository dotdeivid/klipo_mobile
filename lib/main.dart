import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/features/ui/feature_flags.dart';
import 'editor/application/editor_ports.dart';
import 'editor/presentation/builtin_tools.dart' show builtinEditorFeature;
import 'core/features/ui/feature_registry.dart';
import 'features/about/about_feature.dart';
import 'features/adjust/adjust.dart';
import 'features/audio/audio.dart';
import 'features/canvas/canvas.dart';
import 'features/duplicate/duplicate.dart';
import 'features/effects/effects.dart';
import 'features/export_resolutions/export_resolutions.dart';
import 'features/filters/filters.dart';
import 'features/freeze/freeze.dart';
import 'features/fullscreen/fullscreen.dart';
import 'features/gallery/gallery.dart';
import 'features/image_overlay/image_overlay.dart';
import 'features/layout_toggle/layout_toggle.dart';
import 'features/lyrics/lyrics.dart';
import 'features/overlay_effects/overlay_effects.dart';
import 'features/replace/replace.dart';
import 'features/speed/speed.dart';
import 'features/stickers/stickers.dart';
import 'features/text_overlay/text_overlay.dart';
import 'features/theme_toggle/theme_toggle.dart';
import 'features/transitions/transitions.dart';
import 'features/voiceover/voiceover.dart';
import 'features/volume/volume.dart';
import 'settings/application/theme_mode_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  LicenseRegistry.addLicense(_speechLicense);
  // Optional features: remove an entry (and its folder in lib/features/) or
  // pass --dart-define=KLIPO_DISABLED_FEATURES=id1,id2 to turn them off.
  final features = enabledFeatures([
    audioFeature,
    voiceoverFeature,
    textOverlayFeature,
    imageOverlayFeature,
    stickersFeature,
    lyricsFeature,
    speedFeature,
    effectsFeature,
    overlayEffectsFeature,
    filtersFeature,
    adjustFeature,
    transitionsFeature,
    volumeFeature,
    canvasFeature,
    replaceFeature,
    duplicateFeature,
    freezeFeature,
    fullscreenFeature,
    layoutToggleFeature,
    themeToggleFeature,
    exportResolutionsFeature,
    galleryFeature,
    aboutFeature,
  ]);
  final container = ProviderContainer(
    overrides: [
      ...FeatureRegistry([builtinEditorFeature, ...features]).overrides,
      ...editorPortOverrides,
    ],
  );
  await container.read(themeModeProvider.notifier).restore();
  for (final feature in features) {
    await feature.init?.call(container);
  }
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

/// The on-device speech recognizer and its models.
Stream<LicenseEntry> _speechLicense() async* {
  yield LicenseEntryWithLineBreaks([
    'tinyasr',
  ], await rootBundle.loadString('assets/licenses/tinyasr.txt'));
}
