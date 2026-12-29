// Bridge contract of the app itself: settings and the media permission.
// Regenerate with: dart run pigeon --input pigeons/app_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/engine/generated/app_api.g.dart',
    kotlinOut:
        'android/app/src/main/kotlin/com/klipo/klipo_mobile/bridge/AppApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.bridge',
      errorClassName: 'AppApiError',
    ),
    dartPackageName: 'klipo_mobile',
  ),
)
/// Installed app version.
class AppVersionMessage {
  AppVersionMessage({required this.name, required this.build});

  String name;
  int build;
}

@HostApi()
abstract class AppSettingsApi {
  /// Makes Android use the app's light or dark theme for what it draws
  /// before the app starts, such as the splash screen (Android 12+).
  void setDarkTheme(bool dark);

  /// Version name and build number of the installed app.
  AppVersionMessage appVersion();

  /// Opens [url] in the browser; does nothing when no app can handle it.
  void openUrl(String url);
}

/// How much of the device's photos and videos the app may read.
enum MediaAccessMessage {
  /// All of them.
  full,

  /// Only the ones the user chose (Android 14 partial access).
  partial,
  denied,
}

@HostApi()
abstract class MediaPermissionApi {
  /// What the app may read now, without asking.
  MediaAccessMessage status();

  /// Shows the system permission dialog and returns the result. Returns the
  /// current status without a dialog when Android no longer shows it.
  @async
  MediaAccessMessage request();
}
