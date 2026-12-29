import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/features/ui/feature_registry.dart';
import 'package:klipo_mobile/core/features/ui/klipo_feature.dart';
import 'package:klipo_mobile/editor/application/audio_levels.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_view.dart';
import 'package:klipo_mobile/editor/presentation/timeline/widgets/timeline_badges.dart';
import 'package:klipo_mobile/editor/presentation/timeline/widgets/timeline_overlays.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/clip_faker.dart';

/// Thumbnails that never arrive: the tiles stay as placeholders.
class _NoThumbnails implements ThumbnailSource {
  @override
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) => Future.any(const []);

  @override
  Future<void> cancelThumbnail(int requestId) async {}
}

class _StillPlayback extends PlaybackController {
  @override
  PlaybackViewState build() => const PlaybackViewState();

  @override
  Future<void> pause() async {}
}

void main() {
  testWidgets('selecting a piece frames it with handles and its duration', (
    tester,
  ) async {
    final video = fakeClip(id: 'video', endUs: 4000000);
    final audio = fakeAudio(id: 'audio', endUs: 2000000, name: 'Song');
    final container = ProviderContainer(
      overrides: [
        featureRegistryProvider.overrideWithValue(
          FeatureRegistry([
            KlipoFeature(
              id: 'audio',
              timelineRows: [
                TimelineRow(
                  id: 'audio',
                  order: 10,
                  kind: TimelineRowKind.audio,
                  icon: Icons.music_note,
                  addLabel: 'Agregar audio',
                  onAdd: (_, _) {},
                ),
              ],
            ),
          ]),
        ),
        playbackProvider.overrideWith(_StillPlayback.new),
        thumbnailSourceProvider.overrideWithValue(_NoThumbnails()),
        audioLevelsProvider.overrideWith((ref, uri) async => Uint8List(0)),
      ],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier)
      ..open(Project([video], CanvasFormat.original, false, [audio]));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SizedBox(width: 800, child: TimelineView())),
        ),
      ),
    );

    Finder inPiece(String id, Type type) => find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.byType(type),
    );

    // (selected id, ids that must carry the decorations).
    final cases = <String?, List<String>>{
      null: [],
      'video': ['video'],
      'audio': ['audio'],
    };
    for (final MapEntry(key: selected, value: decorated) in cases.entries) {
      editor.toggleSelection(selected);
      await tester.pump();
      for (final id in ['video', 'audio']) {
        final expected = decorated.contains(id) ? 1 : 0;
        final reason = 'selected $selected, piece $id';
        expect(
          inPiece(id, SelectionFrame),
          findsNWidgets(expected),
          reason: reason,
        );
        expect(
          inPiece(id, TrimHandle),
          findsNWidgets(expected * 2),
          reason: reason,
        );
        expect(
          inPiece(id, DurationBadge),
          findsNWidgets(expected),
          reason: reason,
        );
      }
    }
  });
}
