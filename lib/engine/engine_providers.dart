import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_info.dart';
import 'engine_events.dart';
import 'engine_ports.dart';
import 'native_export_engine.dart';
import 'native_frame_saver.dart';
import 'native_media_picker.dart';
import 'native_media_probe.dart';
import 'native_playback_engine.dart';
import 'native_project_storage.dart';
import 'native_thumbnail_source.dart';
import 'system_theme.dart';

export 'engine_ports.dart';

/// What the native engine reports on its own; the playback and export ports
/// read their streams from it.
final engineEventsProvider = Provider<EngineEvents>((ref) {
  final events = EngineEvents();
  ref.onDispose(events.dispose);
  return events;
});

// Each port is its own provider, so a test overrides just the ones it needs.
final playbackEngineProvider = Provider<PlaybackEngine>(
  (ref) => NativePlaybackEngine(ref.watch(engineEventsProvider)),
);

final mediaPickerProvider = Provider<MediaPickerPort>(
  (ref) => NativeMediaPicker(),
);

final mediaProbeProvider = Provider<MediaProbe>((ref) => NativeMediaProbe());

final thumbnailSourceProvider = Provider<ThumbnailSource>(
  (ref) => NativeThumbnailSource(),
);

final frameSaverProvider = Provider<FrameSaver>((ref) => NativeFrameSaver());

final exportEngineProvider = Provider<ExportEngine>(
  (ref) => NativeExportEngine(ref.watch(engineEventsProvider)),
);

final projectStorageProvider = Provider<ProjectStorage>(
  (ref) => NativeProjectStorage(),
);

final systemThemeProvider = Provider<SystemTheme>((ref) => NativeSystemTheme());

final appInfoProvider = Provider<AppInfo>((ref) => NativeAppInfo());
