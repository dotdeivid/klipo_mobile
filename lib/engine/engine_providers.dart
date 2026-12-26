import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_info.dart';
import 'engine_ports.dart';
import 'system_theme.dart';
import 'video_engine.dart';

export 'engine_ports.dart';

final videoEngineProvider = Provider<VideoEngine>((ref) {
  final engine = VideoEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

// Each port is derived from the engine, so overriding [videoEngineProvider]
// (e.g. with a fake) replaces all of them.
final playbackEngineProvider = Provider<PlaybackEngine>(
  (ref) => ref.watch(videoEngineProvider),
);

final mediaPickerProvider = Provider<MediaPickerPort>(
  (ref) => ref.watch(videoEngineProvider),
);

final mediaProbeProvider = Provider<MediaProbe>(
  (ref) => ref.watch(videoEngineProvider),
);

final thumbnailSourceProvider = Provider<ThumbnailSource>(
  (ref) => ref.watch(videoEngineProvider),
);

final frameSaverProvider = Provider<FrameSaver>(
  (ref) => ref.watch(videoEngineProvider),
);

final exportEngineProvider = Provider<ExportEngine>(
  (ref) => ref.watch(videoEngineProvider),
);

final projectStorageProvider = Provider<ProjectStorage>(
  (ref) => ref.watch(videoEngineProvider),
);

final systemThemeProvider = Provider<SystemTheme>((ref) => NativeSystemTheme());

final appInfoProvider = Provider<AppInfo>((ref) => NativeAppInfo());
