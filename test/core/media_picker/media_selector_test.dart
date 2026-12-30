import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/features/ui/feature_registry.dart';
import 'package:klipo_mobile/core/features/ui/klipo_feature.dart';
import 'package:klipo_mobile/core/media_picker/media_access.dart';
import 'package:klipo_mobile/core/media_picker/media_selector.dart';
import 'package:klipo_mobile/core/media_picker/media_selector_provider.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/settings/application/settings_store_provider.dart';
import 'package:klipo_mobile/settings/data/settings_store.dart';

class _FakeSystemPicker implements MediaPickerPort {
  @override
  Future<String?> pickMedia() async => 'system://one';

  @override
  Future<List<String>> pickManyMedia() async => ['system://many'];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGallery implements MediaSelector {
  @override
  Future<String?> pickOne() async => 'gallery://one';

  @override
  Future<List<String>> pickMany() async => ['gallery://many'];
}

class _FakeAccess implements MediaAccessPort {
  _FakeAccess(this.current, {this.afterRequest = MediaAccess.full});

  MediaAccess current;
  final MediaAccess afterRequest;
  var requests = 0;

  @override
  Future<MediaAccess> status() async => current;

  @override
  Future<MediaAccess> request() async {
    requests++;
    return current = afterRequest;
  }
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('klipo_picker'));
  tearDown(() => directory.deleteSync(recursive: true));

  ProviderContainer containerWith({
    required MediaAccessPort access,
    bool galleryOn = true,
    bool galleryRegistered = true,
  }) {
    final container = ProviderContainer(
      overrides: [
        featureRegistryProvider.overrideWithValue(
          FeatureRegistry([
            if (galleryRegistered)
              KlipoFeature(
                id: 'gallery',
                mediaPickers: [
                  MediaPickerOverride(
                    id: 'gallery',
                    enabled: (_) => galleryOn,
                    create: (_) => _FakeGallery(),
                  ),
                ],
              ),
          ]),
        ),
        mediaPickerProvider.overrideWithValue(_FakeSystemPicker()),
        mediaAccessPortProvider.overrideWithValue(access),
        settingsStoreProvider.overrideWithValue(
          SettingsStore(() async => File('${directory.path}/settings.json')),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the gallery is used only when registered, on and permitted', () async {
    final cases =
        <
          String,
          ({MediaAccess access, bool on, bool registered, String expected})
        >{
          'on and full access': (
            access: MediaAccess.full,
            on: true,
            registered: true,
            expected: 'gallery://one',
          ),
          'partial access still uses the gallery': (
            access: MediaAccess.partial,
            on: true,
            registered: true,
            expected: 'gallery://one',
          ),
          'switch off': (
            access: MediaAccess.full,
            on: false,
            registered: true,
            expected: 'system://one',
          ),
          'module disabled': (
            access: MediaAccess.full,
            on: true,
            registered: false,
            expected: 'system://one',
          ),
          'permission denied': (
            access: MediaAccess.denied,
            on: true,
            registered: true,
            expected: 'system://one',
          ),
        };
    for (final entry in cases.entries) {
      final c = entry.value;
      final container = containerWith(
        access: _FakeAccess(c.access),
        galleryOn: c.on,
        galleryRegistered: c.registered,
      );
      final selector = container.read(mediaSelectorProvider);
      expect(await selector.pickOne(), c.expected, reason: entry.key);
      expect(await selector.pickMany(), [
        c.expected.replaceFirst('one', 'many'),
      ], reason: entry.key);
    }
  });

  test('the permission is asked once ever, and never when granted', () async {
    final denied = _FakeAccess(
      MediaAccess.denied,
      afterRequest: MediaAccess.denied,
    );
    final container = containerWith(access: denied);
    final gate = container.read(mediaAccessGateProvider);
    await gate.askOnce();
    await gate.askOnce();
    // A new launch (fresh gate over the same settings file).
    await containerWith(access: denied).read(mediaAccessGateProvider).askOnce();
    expect(denied.requests, 1);

    final granted = _FakeAccess(MediaAccess.full);
    await containerWith(access: granted)
        .read(mediaAccessGateProvider)
        .askOnce();
    expect(granted.requests, 0);
  });
}
