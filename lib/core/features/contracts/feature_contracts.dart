import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'overlay_content_codec.dart';
import 'overlay_export.dart';

/// How the overlay kinds of the enabled features are saved. `main.dart`
/// overrides it; empty by default, so projects keep unknown kinds raw.
final overlayCodecsProvider = Provider<OverlayContentCodecs>(
  (ref) => OverlayContentCodecs.none,
);

/// The exporters of the overlay kinds of the enabled features (the core's
/// own text and picture ones are added by the export).
final featureOverlayExportersProvider = Provider<OverlayExporters>(
  (ref) => OverlayExporters.none,
);
