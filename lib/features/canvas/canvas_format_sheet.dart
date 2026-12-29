import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/domain/canvas_format.dart';
import '../../editor/presentation/widgets/canvas_format_labels.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

/// Lets the user change the shape of the canvas of the open project.
Future<void> showCanvasFormatSheet(BuildContext context, WidgetRef ref) {
  return showEditorPanel<void>(
    context,
    isScrollControlled: true,
    builder: (context) => const _CanvasFormatSheet(),
  );
}

class _CanvasFormatSheet extends ConsumerWidget {
  const _CanvasFormatSheet();

  static const _shapeBox = 32.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(editorProvider.select((s) => s.project.canvas));
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final format in CanvasFormat.values)
              ListTile(
                selected: format == current,
                leading: SizedBox.square(
                  dimension: _shapeBox,
                  child: Center(
                    child: format.aspectRatio == null
                        ? Icon(Icons.crop_original, size: _shapeBox * 0.8)
                        : AspectRatio(
                            aspectRatio: format.aspectRatio!,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
                title: Text(format.title),
                subtitle: Text(format.useCase),
                trailing: format == current ? const Icon(Icons.check) : null,
                onTap: () {
                  ref.read(editorProvider.notifier).clips.setCanvas(format);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}
