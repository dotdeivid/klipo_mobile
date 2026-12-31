import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/builtin_tools.dart'
    show builtinEditorFeature;
import 'package:klipo_mobile/core/features/ui/feature_flags.dart';
import 'package:klipo_mobile/core/features/ui/feature_registry.dart';
import 'package:klipo_mobile/core/features/ui/klipo_feature.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/presentation/widgets/edit_toolbar.dart';
import 'package:klipo_mobile/editor/presentation/widgets/editor_panel.dart';
import 'package:klipo_mobile/features/image_overlay/image_overlay.dart';
import 'package:klipo_mobile/features/lyrics/lyrics.dart';
import 'package:klipo_mobile/features/stickers/stickers.dart';
import 'package:klipo_mobile/features/text_overlay/text_overlay.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/clip_faker.dart';

/// A feature with one tool per label, for the given selections.
KlipoFeature _fake(
  String id,
  Map<EditorContext, int> placements, {
  String? shortcut,
  List<String>? pressed,
}) => KlipoFeature(
  id: id,
  editorTools: [
    EditorTool(
      id: id,
      icon: Icons.star,
      label: id,
      placements: placements,
      sideShortcutLabel: shortcut,
      onPressed: (_, _, _) => pressed?.add(id),
    ),
  ],
);

void main() {
  testWidgets('toolbar and shortcuts show what the registry contributes', (
    tester,
  ) async {
    final pressed = <String>[];
    final features = [
      _fake('late', {EditorContext.idle: 70}, pressed: pressed),
      _fake(
        'early',
        {EditorContext.idle: 5, EditorContext.video: 5},
        shortcut: 'Early shortcut',
        pressed: pressed,
      ),
      _fake('videoOnly', {EditorContext.video: 15}),
    ];

    Future<void> pump(List<KlipoFeature> enabled, {bool select = false}) async {
      final container = ProviderContainer(
        overrides: [
          featureRegistryProvider.overrideWithValue(
            FeatureRegistry([builtinEditorFeature, ...enabled]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier)
        ..open(Project([fakeClip(id: 'a')]));
      if (select) editor.toggleSelection('a');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  EditToolbar(),
                  Expanded(child: EditorSidePanel()),
                ],
              ),
            ),
          ),
        ),
      );
    }

    List<String> labels() => [
      for (final t in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(EditToolbar),
          matching: find.byType(Text),
        ),
      ))
        t.data!,
    ];

    // Idle: core tools around the contributed ones, sorted by order.
    await pump(features);
    expect(labels(), ['Agregar', 'early', 'Dividir', 'late']);
    expect(find.text('Early shortcut'), findsOneWidget);
    await tester.tap(find.text('Early shortcut'));
    await tester.tap(find.text('late'));
    expect(pressed, ['early', 'late']);

    // A clip selected: only the tools placed there.
    await pump(features, select: true);
    expect(labels(), ['Dividir', 'early', 'Tamaño', 'videoOnly', 'Eliminar']);

    // A disabled feature leaves no button and no shortcut.
    await pump(enabledFeatures(features, disabled: {'early', 'videoOnly'}));
    expect(labels(), ['Agregar', 'Dividir', 'late']);
    expect(find.text('Early shortcut'), findsNothing);

    // No features at all: the editor still has its own tools.
    await pump(const []);
    expect(labels(), ['Agregar', 'Dividir']);
  });

  test('rows and the overlay tap do not depend on the text or picture '
      'features', () {
    String rows(FeatureRegistry r) =>
        [for (final row in r.timelineRows) '${row.kind.name}:${row.addLabel}']
            .join(', ');

    // Stickers and lyrics alone keep their rows and can be tapped.
    final alone = FeatureRegistry([
      builtinEditorFeature,
      stickersFeature,
      lyricsFeature,
    ]);
    expect(rows(alone), 'text:Agregar animación, image:Agregar sticker');
    expect(alone.previewLayers.map((l) => l.id), contains('overlays'));
    // With them, the text and picture features' rows win, once each.
    final all = FeatureRegistry([
      builtinEditorFeature,
      textOverlayFeature,
      imageOverlayFeature,
      stickersFeature,
      lyricsFeature,
    ]);
    expect(rows(all), 'text:Agregar texto, image:Agregar imagen');
    expect(all.previewLayers.where((l) => l.id == 'overlays'), hasLength(1));
  });

  test('disabled feature ids are parsed from the define', () {
    expect(parseDisabledFeatures(' speed, ,effects '), {'speed', 'effects'});
    expect(parseDisabledFeatures(''), isEmpty);
  });
}
