import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/feature_registry.dart';
import '../../editor/application/editor_controller.dart';
import '../../settings/application/settings_store_provider.dart';
import '../../editor/domain/clip.dart';
import '../application/export_controller.dart';
import '../domain/export_failure.dart';
import '../domain/export_options.dart';
import '../domain/export_events.dart';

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
    // Without a step that asks, the export is one original-size video.
    final step = ref.read(featureRegistryProvider).exportStep;
    if (step == null) {
      controller.start(project);
    } else {
      final store = ref.read(settingsStoreProvider);
      final (fps, quality) = await store.readExportOptions();
      if (!context.mounted) return;
      final picked = await step.choose(
        context,
        controller.nativeShortSide(project),
        ExportOptions.fromSaved(fps, quality),
        (resolution, frameRate) =>
            controller.estimateBitrates(project, resolution, frameRate),
      );
      if (picked == null || !context.mounted) return;
      // Remembered for next time; failing to save must not stop the export.
      unawaited(
        store
            .writeExportOptions(
              picked.options.frameRate.fps,
              picked.options.quality.name,
            )
            .catchError(
              (Object error) =>
                  developer.log('Cannot save the export options', error: error),
            ),
      );
      controller.start(
        project,
        resolutions: picked.resolutions,
        options: picked.options,
      );
    }
  }
  await _showProgress(context, controller);
}

/// Saves only [audio] as an .m4a in Music and shows the progress until the
/// user closes the result. An export already running is shown instead.
Future<void> showAudioExportDialog(
  BuildContext context,
  WidgetRef ref,
  AudioClip audio,
) async {
  final controller = ref.read(exportProvider.notifier);
  if (!await controller.attachToRunning()) {
    unawaited(controller.startAudio(audio));
  }
  if (!context.mounted) return;
  await _showProgress(context, controller);
}

Future<void> _showProgress(
  BuildContext context,
  ExportController controller,
) async {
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

  // Whether the export is a sound file; kept for the cancelled result, which
  // carries no state of its own.
  bool _audio = false;

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(exportProvider);
    // Closing resets the export while the dialog still fades out: keep
    // showing the result instead of flashing the progress again.
    if (current is ExportDone || current is ExportError) _result = current;
    final state = current is ExportIdle ? (_result ?? current) : current;
    final running = state is ExportRunning;
    switch (state) {
      case ExportRunning(:final audioOnly) ||
          ExportDone(:final audioOnly) ||
          ExportError(:final audioOnly):
        _audio = audioOnly;
      default:
    }
    return PopScope(
      canPop: !running,
      child: AlertDialog(
        title: Text(switch (state) {
          ExportRunning(:final index, :final total, :final resolution)
              when total > 1 =>
            'Exportando ${index + 1} de $total · ${resolution.label}',
          ExportRunning() ||
          ExportIdle() => _audio ? 'Exportando audio' : 'Exportando',
          ExportDone(:final saved) =>
            _audio
                ? 'Audio guardado'
                : saved.length > 1
                ? 'Videos guardados'
                : 'Video guardado',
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
                _audio
                    ? 'Lo encontrás en la carpeta Music.'
                    : 'Lo encontrás en la galería, en la carpeta Movies.',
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
            Text(
              _audio
                  ? 'No se guardó ningún audio.'
                  : 'No se guardó ningún video.',
            ),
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
