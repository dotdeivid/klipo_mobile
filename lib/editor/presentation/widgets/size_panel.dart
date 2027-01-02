import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/cache/cache_providers.dart';
import '../../../core/features/ui/feature_registry.dart';
import '../../application/editor_controller.dart';
import '../../application/element_scale.dart';
import '../../application/playback_controller.dart';
import '../../application/reference_canvas.dart';
import '../../domain/overlay_edits.dart';
import '../../domain/project_queries.dart';
import 'editor_panel.dart';

/// Lets the user type the size of the overlay [overlayId], or of the video
/// clip or picture [clipId]: a percentage of its own size, or its width and
/// height in reference pixels (see [ReferenceCanvas]). Pauses the preview.
Future<void> showSizePanel(
  BuildContext context,
  WidgetRef ref, {
  String? overlayId,
  String? clipId,
}) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  await showEditorPanel<void>(
    context,
    // Its own name: the pause above comes before the panel opens, when the
    // tool's name is no longer passed on (see pressTool).
    id: ('size', overlayId ?? clipId),
    isScrollControlled: true,
    builder: (_) => _SizePanel(overlayId: overlayId, clipId: clipId),
  );
}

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
    if (clip == null || clip.sourceAspectRatio <= 0) {
      return const SizedBox.shrink();
    }
    final scale = clip.transform.scale;
    return SizeForm(
      // The clip's own shape fitted to the canvas, as the preview and the
      // export place it.
      size: ReferenceCanvas.fit(clip.sourceAspectRatio, canvas) * scale,
      scale: scale,
      onApply: (scale) => editor.clips.setTransform(
        clip.id,
        clip.transform.copyWith(scale: scale),
      ),
    );
  }
}

enum _Unit { percent, pixels }

/// The field the user typed in last, the one the scale comes from.
enum _Field { percent, width, height }

/// The size fields of an element now [size] (reference pixels) at [scale]:
/// a percentage, or a width and height that keep its shape. Applying hands
/// [onApply] the new scale, within the limits of a pinch, and closes; with
/// nothing typed it changes nothing.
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

  /// The field the scale comes from; null while none was typed in.
  _Field? _edited;

  final _percent = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();

  @override
  void initState() {
    super.initState();
    _show(widget.scale);
  }

  @override
  void dispose() {
    _percent.dispose();
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  /// Fills every field with the size at [scale].
  void _show(double scale) {
    final size = widget.scale > 0
        ? widget.size * (scale / widget.scale)
        : widget.size;
    _percent.text = '${(scale * 100).round()}';
    _width.text = '${size.width.round()}';
    _height.text = '${size.height.round()}';
  }

  /// Field [field] was typed in: the other side follows to keep the shape.
  void _changed(_Field field, String text) {
    _edited = field;
    if (field == _Field.percent || widget.size.isEmpty) return;
    final other = field == _Field.width ? _height : _width;
    final value = double.tryParse(text);
    if (value == null) {
      other.clear();
      return;
    }
    final ratio = widget.size.height / widget.size.width;
    final side = field == _Field.width ? value * ratio : value / ratio;
    other.text = '${side.round()}';
  }

  /// The scale the typed field asks for, before the pinch limits; null while
  /// it holds no number or nothing was typed.
  double? get _typedScale {
    final double? value;
    final double whole;
    switch (_edited) {
      case null:
        return null;
      case _Field.percent:
        value = double.tryParse(_percent.text);
        whole = 100 * widget.scale;
      case _Field.width:
        value = double.tryParse(_width.text);
        whole = widget.size.width;
      case _Field.height:
        value = double.tryParse(_height.text);
        whole = widget.size.height;
    }
    if (value == null || value <= 0 || whole <= 0) return null;
    return widget.scale * value / whole;
  }

  void _switchTo(_Unit unit) {
    final scale = _typedScale;
    setState(() {
      _unit = unit;
      if (scale == null) {
        // Nothing usable typed: the fields start over from the element.
        _show(widget.scale);
        _edited = null;
        return;
      }
      // What was typed carries over to the other unit.
      _show(scale.clamp(minElementScale, maxElementScale));
      _edited = unit == _Unit.percent ? _Field.percent : _Field.width;
    });
  }

  void _apply() {
    final scale = _typedScale;
    // A field left empty or at 0: nothing to apply yet.
    if (_edited != null && scale == null) return;
    if (scale != null) {
      widget.onApply(scale.clamp(minElementScale, maxElementScale));
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    Widget field(
      _Field id,
      TextEditingController controller,
      String label,
      String suffix,
    ) => Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: digits,
        onChanged: (text) => _changed(id, text),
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
              onSelectionChanged: (unit) => _switchTo(unit.first),
            ),
            const SizedBox(height: 16),
            Row(
              children: _unit == _Unit.percent
                  ? [field(_Field.percent, _percent, 'Porcentaje', '%')]
                  : [
                      field(_Field.width, _width, 'Ancho', 'px'),
                      const SizedBox(width: 12),
                      field(_Field.height, _height, 'Alto', 'px'),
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
