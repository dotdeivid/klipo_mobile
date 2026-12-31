import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/spacing.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/clip_filter.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/category_tab.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';
import 'filter_catalog.dart';

/// Lets the user pick a color filter for clip [clipId], or for every clip
/// when null. Tapping a filter applies it at once.
Future<void> showFilterSheet(
  BuildContext context,
  WidgetRef ref,
  String? clipId,
) {
  return showEditorPanel<void>(
    context,
    builder: (context) => _FilterSheet(clipId: clipId),
  );
}

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.clipId});

  final String? clipId;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clipId = widget.clipId;
    // The filter the target has; with every clip, only when they all share it.
    final filters = clipId == null
        ? {for (final c in project.clips) c.filter}
        : {project.findVisual(clipId)?.filter};
    final hasCurrent = filters.length == 1;
    final current = hasCurrent ? filters.first : null;
    final catalog = ref.watch(filterCatalogProvider);
    final editor = ref.read(editorProvider.notifier);

    return SheetScaffold(
      title: clipId == null ? 'Filtros de todos los clips' : 'Filtros',
      trailing: clipId != null && project.clips.length > 1
          ? TextButton(
              onPressed: () => editor.clips.setFilter(null, current),
              child: const Text('Aplicar a todos'),
            )
          : null,
      padding: Spacing.sheetCompact,
      children: [
        catalog.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No se pudieron cargar los filtros'),
          ),
          data: (categories) {
            final category = categories.firstWhere(
              (c) => c.id == _categoryId,
              orElse: () => categories.firstWhere(
                (c) => c.filters.any((f) => f.id == current),
                orElse: () => categories.first,
              ),
            );
            return Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in categories)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: CategoryTab(
                              label: c.name,
                              selected: c.id == category.id,
                              onTap: () => setState(() => _categoryId = c.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _FilterTile(
                            name: 'Ninguno',
                            asset: filterSampleAsset,
                            selected: hasCurrent && current == null,
                            onTap: () => editor.clips.setFilter(clipId, null),
                          ),
                          // Not a color: it blurs the whole clip.
                          _FilterTile(
                            name: 'Desenfoque',
                            asset: filterSampleAsset,
                            blurred: true,
                            selected: hasCurrent && current == blurFilterId,
                            onTap: () =>
                                editor.clips.setFilter(clipId, blurFilterId),
                          ),
                          for (final f in category.filters)
                            _FilterTile(
                              name: f.name,
                              asset: f.thumbAsset,
                              selected: hasCurrent && current == f.id,
                              onTap: () => editor.clips.setFilter(clipId, f.id),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// A square thumbnail (the sample with the filter applied) with its name
/// below; the chosen one has a border.
class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.name,
    required this.asset,
    required this.selected,
    required this.onTap,
    this.blurred = false,
  });

  final String name;
  final String asset;
  final bool blurred;
  final bool selected;
  final VoidCallback onTap;

  static const _side = 84.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: _side,
          child: Column(
            children: [
              Container(
                width: _side,
                height: _side,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? scheme.primary : Colors.transparent,
                    width: 3,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: ImageFiltered(
                    enabled: blurred,
                    imageFilter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                    child: Image.asset(asset, fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
