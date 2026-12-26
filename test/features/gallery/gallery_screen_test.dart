import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/gallery/gallery_repository.dart';
import 'package:klipo_mobile/features/gallery/gallery_screen.dart';
import 'package:klipo_mobile/features/gallery/generated/gallery_api.g.dart';
import 'package:material_ui/material_ui.dart';

class _FakeGalleryRepository implements GalleryRepository {
  @override
  Future<List<GalleryFolderMessage>> folders() async => [
    GalleryFolderMessage(id: 'cam', name: 'Camera', count: 3, coverUri: 'c'),
    GalleryFolderMessage(
      id: 'shots',
      name: 'Screenshots',
      count: 1,
      coverUri: 's',
    ),
  ];

  @override
  Future<List<GalleryItemMessage>> items(
    String folderId, {
    required int offset,
    required int limit,
  }) async => offset > 0
      ? []
      : [
          for (final n in [1, 2, 3])
            GalleryItemMessage(
              uri: '$folderId/$n',
              isVideo: n != 3,
              durationMs: 65000,
            ),
        ];

  @override
  Future<Uint8List?> thumbnail(String uri) async => null;

  @override
  void cancelThumbnail(String uri) {}
}

void main() {
  testWidgets('folders open a grid; picks come back in the order tapped', (
    tester,
  ) async {
    List<String>? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          galleryRepositoryProvider.overrideWithValue(_FakeGalleryRepository()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await Navigator.of(context)
                  .push<List<String>>(
                    MaterialPageRoute(
                      builder: (_) => const GalleryScreen(multiple: true),
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Cámara'), findsOneWidget);
    expect(find.text('Capturas de pantalla'), findsOneWidget);

    await tester.tap(find.text('Cámara'));
    await tester.pumpAndSettle();
    expect(find.text('1:05'), findsNWidgets(2));

    final tiles = find.byType(GestureDetector);
    await tester.tap(tiles.at(2));
    await tester.tap(tiles.at(0));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('Listo (2)'));
    await tester.pumpAndSettle();

    expect(result, ['cam/3', 'cam/1']);
  });
}
