// Optional feature module: choose several export resolutions. Without it the export is a single original-size video.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/klipo_feature.dart';
import '../../export/domain/export_resolution.dart';

final exportResolutionsFeature = KlipoFeature(
  id: 'export_resolutions',
  exportSteps: [
    ExportStep(
      id: 'export_resolutions',
      choose: (context, nativeShortSide) => showDialog<List<ExportResolution>>(
        context: context,
        builder: (_) => _ResolutionChooser(nativeShortSide: nativeShortSide),
      ),
    ),
  ],
);

class _ResolutionChooser extends StatefulWidget {
  const _ResolutionChooser({required this.nativeShortSide});

  final Future<int?> nativeShortSide;

  @override
  State<_ResolutionChooser> createState() => _ResolutionChooserState();
}

class _ResolutionChooserState extends State<_ResolutionChooser> {
  final _selected = {ExportResolution.original};

  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
    future: widget.nativeShortSide,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final native = snapshot.data;
      final chosen = [
        for (final r in ExportResolution.values)
          if (_selected.contains(r) && isResolutionAvailable(r, native)) r,
      ];
      return AlertDialog(
        title: const Text('Exportar'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final resolution in ExportResolution.values)
              _option(resolution, native, loading),
            if (chosen.length > 1) ...[
              const SizedBox(height: 8),
              const Text('Se exportan una después de la otra.'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: loading || chosen.isEmpty
                ? null
                : () => Navigator.of(context).pop(chosen),
            child: const Text('Exportar'),
          ),
        ],
      );
    },
  );

  Widget _option(ExportResolution resolution, int? native, bool loading) {
    final available = !loading && isResolutionAvailable(resolution, native);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: available && _selected.contains(resolution),
      onChanged: available
          ? (on) => setState(() {
              on == true
                  ? _selected.add(resolution)
                  : _selected.remove(resolution);
            })
          : null,
      title: Text(resolution.label),
    );
  }
}
