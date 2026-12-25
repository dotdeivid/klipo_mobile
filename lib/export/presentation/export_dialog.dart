import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../editor/application/editor_controller.dart';
import '../../engine/engine_failure.dart';
import '../../engine/export_events.dart';
import '../application/export_controller.dart';

/// Starts exporting the current project and shows its progress until the
/// user closes the result.
Future<void> showExportDialog(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(exportProvider.notifier);
  controller.start(ref.read(editorProvider).project);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ExportDialog(),
  );
  controller.dismiss();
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
          ExportRunning() || ExportIdle() => 'Exportando',
          ExportDone() => 'Video guardado',
          ExportError(:final failure)
              when failure.kind == EngineFailureKind.cancelled =>
            'Exportación cancelada',
          ExportError() => 'No se pudo exportar',
        }),
        content: switch (state) {
          ExportRunning(:final percent) => _Progress(percent),
          ExportIdle() => const _Progress(0),
          ExportDone(:final warnings) => Text(
            [
              'Lo encontrás en la galería, en la carpeta Movies.',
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
