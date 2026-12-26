import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lets the user choose videos and photos from the device. The app only
/// talks to this port, so the implementation (Android's system picker or an
/// in-app gallery) can be swapped without the callers noticing.
abstract interface class MediaSelector {
  /// One content URI, or null when the user cancels.
  Future<String?> pickOne();

  /// Several content URIs in the order chosen; empty when the user cancels.
  Future<List<String>> pickMany();
}

/// A feature's replacement for the default (system) [MediaSelector]. The
/// first registered one is used while [enabled] says so and the app may read
/// the device's media.
class MediaPickerOverride {
  const MediaPickerOverride({
    required this.id,
    required this.enabled,
    required this.create,
  });

  final String id;

  /// Whether to use it now (e.g. a user setting); watched, so it can change
  /// live.
  final bool Function(Ref ref) enabled;
  final MediaSelector Function(Ref ref) create;
}

/// The navigator of the app, for pickers that open their own screen.
final klipoNavigatorKey = GlobalKey<NavigatorState>();
