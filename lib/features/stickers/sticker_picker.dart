import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/presentation/widgets/editor_panel.dart';
import 'sticker_catalog.dart';

/// Lets the user pick a sticker: a tab per category with a grid of animated
/// previews. Returns the codepoint of the chosen one, null when closed.
Future<String?> showStickerPicker(BuildContext context) =>
    showEditorPanel<String>(
      context,
      isScrollControlled: true,
      builder: (panel) => const _StickerPicker(),
    );

class _StickerPicker extends ConsumerWidget {
  const _StickerPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(stickerCatalogProvider);
    final height = MediaQuery.sizeOf(context).height * 0.5;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: catalog.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) =>
              const Center(child: Text('No se pudo cargar la biblioteca.')),
          data: (entries) {
            final byCategory = {
              for (final category in stickerCategories.keys)
                category: [
                  for (final e in entries)
                    if (e.category == category) e,
                ],
            }..removeWhere((_, list) => list.isEmpty);
            return DefaultTabController(
              length: byCategory.length,
              child: Column(
                children: [
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      for (final category in byCategory.keys)
                        Tab(text: stickerCategories[category]),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        for (final list in byCategory.values)
                          _StickerGrid(entries: list),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StickerGrid extends StatelessWidget {
  const _StickerGrid({required this.entries});

  final List<StickerEntry> entries;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: const EdgeInsets.all(12),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 72,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
    ),
    itemCount: entries.length,
    itemBuilder: (context, i) {
      final codepoint = entries[i].codepoint;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.pop(context, codepoint),
        child: Padding(
          padding: const EdgeInsets.all(4),
          // A grid full of them: half the frames are plenty.
          child: Lottie.asset(
            'assets/stickers/noto/$codepoint.json',
            frameRate: const FrameRate(30),
          ),
        ),
      );
    },
  );
}
