import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/cache/cache_providers.dart';
import '../../../core/features/ui/feature_registry.dart';
import '../../../engine/engine_providers.dart';
import '../../application/editor_controller.dart';
import '../../application/reference_canvas.dart';
import '../../domain/overlay_edits.dart';
import '../../domain/project_queries.dart';
import 'editor_panel.dart';

/// Smallest and largest scale an element can take, as with the fingers.
const _minScale = 0.1;
const _maxScale = 10.0;

/// Lets the user type the size of the overlay [overlayId], or of the video
/// clip or picture [clipId]: a percentage of its own size, or its width and
/// height in reference pixels (see [ReferenceCanvas]).
Future<void> showSizePanel(
  BuildContext context, {
  String? overlayId,
  String? clipId,
}) => showEditorPanel<void>(
  context,
  isScrollControlled: true,
  builder: (_) => _SizePanel(overlayId: overlayId, clipId: clipId),
);

class _SizePanel extends ConsumerWidget {
  const _SizePanel({this.overlayId, this.clipId});

  final String? overlayId;
  final String? clipId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final canvas = ReferenceCanvas.sized(project.canvasAspectRatio);
    final editor = ref.read(editorProvider.notifier);
    final overlay = overlayId == null ? null : project.findOverlay(overlayId!);
    if (overlay != null) {
      final kinds = ref.watch(featureRegistryProvider).overlayKinds;
      final size = kinds
          .of(overlay.content)
          ?.sizeOf(
            overlay.content,
            canvas,
            overlay.placement.scale,
            ref.watch(cacheScopeProvider),
          );
      if (size == null || size.isEmpty) return const SizedBox.shrink();
      return SizeForm(
        size: size,
        scale: overlay.placement.scale,
        onApply: (scale) => editor.overlays.updateOverlay(
          overlay.id,
          (o) => o.copyWith(placement: o.placement.copyWith(scale: scale)),
        ),
      );
    }
    final clip = clipId == null ? null : project.findVisual(clipId!);
    if (clip == null) return const SizedBox.shrink();
    return FutureBuilder(
      future: ref.read(mediaProbeProvider).probe(clip.sourceUri),
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (snapshot.hasError ||
            (info != null && (info.width <= 0 || info.height <= 0))) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No se pudo leer el tamaño del clip.')),
          );
        }
        if (info == null) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final turned = info.rotationDegrees % 180 != 0;
        final aspect = turned
            ? info.height / info.width
            : info.width / info.height;
        // Fitted to the canvas, as the preview and the export place it.
        final fitted = canvas.aspectRatio > aspect
            ? Size(canvas.height * aspect, canvas.height)
            : Size(canvas.width, canvas.width / aspect);
        return SizeForm(
          size: fitted * clip.transform.scale,
          scale: clip.transform.scale,
          onApply: (scale) => editor.clips.setTransform(
            clip.id,
            clip.transform.copyWith(scale: scale),
          ),
        );
      },
    );
  }
}

enum _Unit { percent, pixels }

/// The size fields of an element now [size] (reference pixels) at [scale]:
/// a percentage, or a width and height that keep its shape. Applying hands
/// [onApply] the new scale, within the limits of a pinch, and closes.
class SizeForm extends StatefulWidget {
  const SizeForm({
    required this.size,
    required this.scale,
    required this.onApply,
    super.key,
  });

  final Size size;
  final double scale;
  final ValueChanged<double> onApply;

  @override
  State<SizeForm> createState() => _SizeFormState();
}

class _SizeFormState extends State<SizeForm> {
  var _unit = _Unit.percent;
  late final _percent = TextEditingController(
    text: '${(widget.scale * 100).round()}',
  );
  late final _width = TextEditingController(
    text: '${widget.size.width.round()}',
  );
  late final _height = TextEditingController(
    text: '${widget.size.height.round()}',
  );

  @override
  void dispose() {
    _percent.dispose();
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  /// Keeps the shape: one side typed sets the other.
  void _sideChanged(String text, {required bool width}) {
    final value = double.tryParse(text);
    if (value == null || widget.size.isEmpty) return;
    final ratio = widget.size.height / widget.size.width;
    final other = width ? value * ratio : value / ratio;
    (width ? _height : _width).text = '${other.round()}';
  }

  /// The scale the fields ask for, or null while they hold no number.
  double? get _scale {
    final double? scale;
    if (_unit == _Unit.percent) {
      final percent = double.tryParse(_percent.text);
      scale = percent == null ? null : percent / 100;
    } else {
      final width = double.tryParse(_width.text);
      scale = width == null || widget.size.width <= 0
          ? null
          : widget.scale * width / widget.size.width;
    }
    if (scale == null || scale <= 0) return null;
    return scale.clamp(_minScale, _maxScale);
  }

  /// Whether the fields of the current unit still show the size it opened
  /// with: applying them would only round the scale.
  bool get _untouched => _unit == _Unit.percent
      ? _percent.text == '${(widget.scale * 100).round()}'
      : _width.text == '${widget.size.width.round()}';

  void _apply() {
    final scale = _scale;
    if (scale == null) return;
    if (!_untouched) widget.onApply(scale);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    Widget field(
      TextEditingController controller,
      String label,
      String suffix, {
      ValueChanged<String>? onChanged,
    }) => Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: digits,
        onChanged: onChanged,
        onSubmitted: (_) => _apply(),
        decoration: InputDecoration(
          labelText: label,
          suffixText: suffix,
          border: const OutlineInputBorder(),
        ),
      ),
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          8,
          24,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Tamaño', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            SegmentedButton<_Unit>(
              segments: const [
                ButtonSegment(value: _Unit.percent, label: Text('Porcentaje')),
                ButtonSegment(value: _Unit.pixels, label: Text('Píxeles')),
              ],
              selected: {_unit},
              onSelectionChanged: (unit) => setState(() => _unit = unit.first),
            ),
            const SizedBox(height: 16),
            Row(
              children: _unit == _Unit.percent
                  ? [field(_percent, 'Porcentaje', '%')]
                  : [
                      field(
                        _width,
                        'Ancho',
                        'px',
                        onChanged: (text) => _sideChanged(text, width: true),
                      ),
                      const SizedBox(width: 12),
                      field(
                        _height,
                        'Alto',
                        'px',
                        onChanged: (text) => _sideChanged(text, width: false),
                      ),
                    ],
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _apply, child: const Text('Aplicar')),
          ],
        ),
      ),
    );
  }
}
