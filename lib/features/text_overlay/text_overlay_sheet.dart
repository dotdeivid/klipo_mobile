import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/cache/cache_providers.dart';
import '../../editor/application/overlay_text_layout.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/text_panel.dart';
import '../../editor/presentation/widgets/text_style_controls.dart';

/// Lets the user write a text and style it: font, weight, size, color and an optional
/// background box. Emojis come from the system keyboard. Returns the content
/// or null when dismissed; [initial] prefills it to edit an existing text.
/// [onChanged] gets every edit, so the preview can follow it live.
Future<TextContent?> showTextOverlaySheet(
  BuildContext context, {
  TextContent? initial,
  ValueChanged<TextContent>? onChanged,
}) {
  return showEditorPanel<TextContent>(
    context,
    isScrollControlled: true,
    builder: (context) =>
        _TextOverlaySheet(initial: initial, onChanged: onChanged),
  );
}

class _TextOverlaySheet extends StatefulWidget {
  const _TextOverlaySheet({this.initial, this.onChanged});

  final TextContent? initial;
  final ValueChanged<TextContent>? onChanged;

  @override
  State<_TextOverlaySheet> createState() => _TextOverlaySheetState();
}

class _TextOverlaySheetState extends State<_TextOverlaySheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial?.text ?? '',
  )..addListener(_publish);
  late TextLook _look = _lookOf(widget.initial ?? const TextContent(text: ''));
  late TextContent _published = _current;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static TextLook _lookOf(TextContent content) => (
    font: content.font,
    weight: content.weight,
    sizeFraction: content.sizeFraction,
    color: content.color,
    background: content.background,
  );

  TextContent _contentOf(TextLook look) => TextContent(
    text: _text.text,
    font: look.font,
    weight: look.weight,
    sizeFraction: look.sizeFraction,
    color: look.color,
    background: look.background,
  );

  TextContent get _current => _contentOf(_look);

  /// Tells the `onChanged` callback about an edit.
  void _publish() {
    final content = _current;
    if (content == _published) return;
    _published = content;
    widget.onChanged?.call(content);
  }

  @override
  Widget build(BuildContext context) => TextPanel(
    title: widget.initial != null ? 'Editar texto' : 'Texto',
    initial: _look,
    text: _text,
    // Only a new, empty text needs the keyboard at once: editing often just
    // changes the style, and the keyboard moves it all.
    autofocus: widget.initial == null,
    preview: (look) => _Preview(content: _contentOf(look)),
    onChanged: (look) {
      _look = look;
      _publish();
    },
    onDone: (look) => Navigator.pop(context, _contentOf(look)),
  );
}

/// The text as it will look in the panel's box, drawn with the same
/// layout as the preview and the export.
class _Preview extends ConsumerWidget {
  const _Preview({required this.content});

  final TextContent content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layouts = OverlayTextLayouts.of(ref.watch(cacheScopeProvider));
    final shown = content.text.trim().isEmpty
        ? content.copyWith(text: 'Texto')
        : content;
    final fontSize = TextPanel.previewFontSize(shown.sizeFraction);
    final size = layouts.measure(shown, fontSize);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: CustomPaint(
        size: size,
        painter: OverlayTextPainter(shown, fontSize, layouts),
      ),
    );
  }
}
