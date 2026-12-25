import 'package:material_ui/material_ui.dart';

import '../../editor/domain/canvas_format.dart';
import '../../editor/presentation/widgets/canvas_format_labels.dart';

/// First step of a new project: choose the canvas. Pops the chosen format.
class CanvasPickerScreen extends StatelessWidget {
  const CanvasPickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo proyecto')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Elegí el formato',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final format in CanvasFormat.values)
                  _FormatCard(
                    format: format,
                    onTap: () => Navigator.of(context).pop(format),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FormatCard extends StatelessWidget {
  const _FormatCard({required this.format, required this.onTap});

  static const _shapeBox = 72.0;

  final CanvasFormat format;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = format.aspectRatio;
    // Fixed size, so cards with a two-line use case line up with the rest.
    return SizedBox(
      width: 150,
      height: 196,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SizedBox.square(
                  dimension: _shapeBox,
                  child: Center(
                    child: ratio == null
                        ? Icon(
                            Icons.crop_original,
                            size: _shapeBox * 0.7,
                            color: theme.colorScheme.onSurfaceVariant,
                          )
                        : AspectRatio(
                            aspectRatio: ratio,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(format.title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  format.useCase,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
