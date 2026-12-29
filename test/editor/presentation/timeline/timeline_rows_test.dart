import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/features/ui/feature_registry.dart';
import 'package:klipo_mobile/core/features/ui/klipo_feature.dart';
import 'package:klipo_mobile/editor/application/audio_levels.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_constants.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_view.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/clip_faker.dart';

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

KlipoFeature _rowFeature(TimelineRowKind kind, List<String> added) =>
    KlipoFeature(
      id: kind.name,
      timelineRows: [
        TimelineRow(
          id: kind.name,
          order: kind.index,
          kind: kind,
          icon: Icons.star,
          addLabel: 'Agregar ${kind.name}',
          onAdd: (_, _) => added.add(kind.name),
        ),
      ],
    );

void main() {
  testWidgets('the timeline shows the registered rows and closes the gaps', (
    tester,
  ) async {
    final added = <String>[];
    final all = [for (final k in TimelineRowKind.values) _rowFeature(k, added)];

    Future<double> pump(List<KlipoFeature> features) async {
      final container = ProviderContainer(
        overrides: [
          featureRegistryProvider.overrideWithValue(FeatureRegistry(features)),
          playbackProvider.overrideWith(_StillPlayback.new),
          thumbnailSourceProvider.overrideWithValue(_NoThumbnails()),
          audioLevelsProvider.overrideWith((ref, uri) async => Uint8List(0)),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .open(Project([fakeClip(id: 'video', endUs: 4000000)]));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 800, child: TimelineView()),
              ),
            ),
          ),
        ),
      );
      return tester.getTopLeft(find.byType(TimelineView)).dy;
    }

    Finder placeholder(TimelineRowKind kind) =>
        find.byKey(ValueKey('placeholder-${kind.name}'));

    // (registered rows, expected top of the text row, expected height).
    const rowGap = TimelineMetrics.rowGapPx;
    const first = TimelineMetrics.firstRowTop;
    const audio = TimelineMetrics.audioHeight + rowGap;
    final overlay = TimelineMetrics.overlayRowHeight(0) + rowGap;
    final cases = <(List<KlipoFeature>, double?, double)>[
      (all, first + audio, first + audio + 2 * overlay),
      (all.sublist(1), first, first + 2 * overlay),
      (const [], null, first),
    ];
    for (final (features, textTop, height) in cases) {
      final origin = await pump(features);
      expect(
        [
          for (final k in TimelineRowKind.values)
            if (placeholder(k).evaluate().isNotEmpty) k,
        ],
        [
          for (final f in features)
            for (final r in f.timelineRows) r.kind,
        ],
      );
      if (textTop != null) {
        expect(
          tester.getTopLeft(placeholder(TimelineRowKind.text)).dy - origin,
          textTop,
        );
      }
      expect(tester.getSize(find.byType(TimelineView)).height, height);
    }

    // An empty row is its own add button.
    await pump(all);
    await tester.tapAt(tester.getCenter(placeholder(TimelineRowKind.text)));
    expect(added, ['text']);
  });
}
