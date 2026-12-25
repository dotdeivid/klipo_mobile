import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../editor/application/editor_controller.dart';
import '../../engine/engine_failure.dart';
import '../../engine/export_events.dart';
import '../application/export_controller.dart';
import '../domain/export_resolution.dart';

/// Asks which resolutions to export, runs them and shows their progress
/// until the user closes the result.
Future<void> showExportDialog(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(exportProvider.notifier);
  final project = ref.read(editorProvider).project;
  // An export still running in the background (e.g. after the activity was
  // recreated) shows its progress instead of asking again.
  final running = await controller.attachToRunning();
  if (!context.mounted) return;
  if (!running) {
    final picked = await showDialog<List<ExportResolution>>(
      context: context,
      builder: (_) => _ResolutionChooser(
        nativeShortSide: controller.nativeShortSide(project),
      ),
    );
    if (picked == null || !context.mounted) return;
    controller.start(project, resolutions: picked);
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ExportDialog(),
  );
  controller.dismiss();
}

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

class _ExportDialog extends ConsumerStatefulWidget {
  const _ExportDialog();

  @override
  ConsumerState<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends ConsumerState<_ExportDialog> {
  ExportState? _result;

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(exportProvider);
    // Closing resets the export while the dialog still fades out: keep
    // showing the result instead of flashing the progress again.
    if (current is ExportDone || current is ExportError) _result = current;
    final state = current is ExportIdle ? (_result ?? current) : current;
    final running = state is ExportRunning;
    return PopScope(
      canPop: !running,
      child: AlertDialog(
        title: Text(switch (state) {
          ExportRunning(:final index, :final total, :final resolution)
              when total > 1 =>
            'Exportando ${index + 1} de $total · ${resolution.label}',
          ExportRunning() || ExportIdle() => 'Exportando',
          ExportDone(:final saved) =>
            saved.length > 1 ? 'Videos guardados' : 'Video guardado',
          ExportError(:final failure)
              when failure.kind == EngineFailureKind.cancelled =>
            'Exportación cancelada',
          ExportError() => 'No se pudo exportar',
        }),
        content: switch (state) {
          ExportRunning(:final percent) => _Progress(percent),
          ExportIdle() => const _Progress(0),
          ExportDone(
            :final warnings,
            :final saved,
            :final failed,
            :final cancelled,
          ) =>
            Text(
              [
                'Lo encontrás en la galería, en la carpeta Movies.',
                if (saved.isNotEmpty) saved.join('\n'),
                for (final f in failed)
                  'No se pudo exportar ${f.resolution.label}: '
                      '${failureMessage(f.failure)}',
                if (cancelled)
                  'Cancelaste: se omitieron las exportaciones restantes.',
                for (final warning in warnings) _warningText(warning),
              ].join('\n\n'),
            ),
          ExportError(:final failure)
              when failure.kind == EngineFailureKind.cancelled =>
            const Text('No se guardó ningún video.'),
          ExportError(:final failure) => Text(failureMessage(failure)),
        },
        actions: [
          if (running)
            TextButton(
              onPressed: () => ref.read(exportProvider.notifier).cancel(),
              child: const Text('Cancelar'),
            )
          else
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
        ],
      ),
    );
  }

  String _warningText(ExportWarning warning) => switch (warning) {
    ResolutionReduced(:final outputHeight) =>
      'Este teléfono no puede guardar la resolución original: '
          'se guardó en ${outputHeight}p.',
    HdrToSdr() =>
      'Este teléfono no puede guardar HDR: se guardó con colores estándar.',
  };
}

class _Progress extends StatelessWidget {
  const _Progress(this.percent);

  final int percent;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      LinearProgressIndicator(value: percent / 100),
      const SizedBox(height: 8),
      Text('$percent %'),
    ],
  );
}
