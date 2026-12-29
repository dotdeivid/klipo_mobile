// Optional feature module: color filters (LUTs) of a clip, or of every clip
// when nothing is selected.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/)
// and carries a filter id on each clip. To remove this module: delete this
// folder and its entry in lib/main.dart; the bundled assets live in
// assets/filters/ (see tool/build_filters.dart).
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'filter_sheet.dart';

final filtersFeature = KlipoFeature(
  id: 'filters',
  editorTools: [
    EditorTool(
      id: 'filters',
      icon: Icons.photo_filter,
      label: 'Filtros',
      placements: const {EditorContext.idle: 60, EditorContext.video: 55},
      onPressed: (context, ref, c) =>
          showFilterSheet(context, ref, c.selectedId),
    ),
  ],
);
