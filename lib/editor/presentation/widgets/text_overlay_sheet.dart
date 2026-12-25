import 'package:material_ui/material_ui.dart';

import '../../application/overlay_text_layout.dart';
import '../../domain/overlay.dart';

/// Swatches for the text and for its background box (ARGB).
const _textColors = [
  0xFFFFFFFF,
  0xFF000000,
  0xFFFFD60A,
  0xFFFF453A,
  0xFFFF9F0A,
  0xFF30D158,
  0xFF0A84FF,
  0xFFBF5AF2,
  0xFFFF2D92,
];
const _backgroundColors = [
  0xB3000000,
  0xFFFFFFFF,
  0xFFFFD60A,
  0xFFFF453A,
  0xFF0A84FF,
  0xFF30D158,
];

const _fontLabels = {
  OverlayFont.sansSerif: 'Clásica',
  OverlayFont.serif: 'Serif',
  OverlayFont.monospace: 'Mono',
  OverlayFont.cursive: 'Cursiva',
};

const _minSize = 0.03;
const _maxSize = 0.15;

/// Lets the user write a text and style it: font, size, color and an optional
/// background box. Emojis come from the system keyboard. Returns the content
/// or null when dismissed; [initial] prefills it to edit an existing text.
Future<TextContent?> showTextOverlaySheet(
  BuildContext context, {
  TextContent? initial,
}) {
  return showModalBottomSheet<TextContent>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _TextOverlaySheet(initial: initial),
  );
}

class _TextOverlaySheet extends StatefulWidget {
  const _TextOverlaySheet({this.initial});

  final TextContent? initial;

  @override
  State<_TextOverlaySheet> createState() => _TextOverlaySheetState();
}

class _TextOverlaySheetState extends State<_TextOverlaySheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial?.text ?? '',
  )..addListener(() => setState(() {}));
  late TextContent _style = widget.initial ?? const TextContent(text: '');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  TextContent get _content => _style.copyWith(text: _text.text);

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                editing ? 'Editar texto' : 'Texto',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              _Preview(content: _content),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Escribí un texto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final font in OverlayFont.values)
                    ChoiceChip(
                      label: Text(
                        _fontLabels[font]!,
                        style: TextStyle(fontFamily: font.family),
                      ),
                      selected: _style.font == font,
                      onSelected: (_) =>
                          setState(() => _style = _style.copyWith(font: font)),
                    ),
                ],
              ),
              Row(
                children: [
                  const Icon(Icons.format_size, size: 20),
                  Expanded(
                    child: Slider(
                      value: _style.sizeFraction.clamp(_minSize, _maxSize),
                      min: _minSize,
                      max: _maxSize,
                      onChanged: (value) => setState(
                        () => _style = _style.copyWith(sizeFraction: value),
                      ),
                    ),
                  ),
                ],
              ),
              Text('Color', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              _Swatches(
                colors: _textColors,
                selected: _style.color,
                onSelected: (color) =>
                    setState(() => _style = _style.copyWith(color: color)),
              ),
              const SizedBox(height: 12),
              Text('Fondo', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              _Swatches(
                colors: _backgroundColors,
                selected: _style.background,
                onSelected: (color) => setState(
                  () => _style = color == null
                      ? _style.copyWith(clearBackground: true)
                      : _style.copyWith(background: color),
                ),
                allowNone: true,
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _text.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, _content),
                  child: const Text('Listo'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The text as it will look, over a neutral backdrop, drawn with the same
/// layout as the preview and the export.
class _Preview extends StatelessWidget {
  const _Preview({required this.content});

  final TextContent content;

  static const _height = 84.0;

  @override
  Widget build(BuildContext context) {
    final shown = content.text.trim().isEmpty
        ? content.copyWith(text: 'Texto')
        : content;
    // The sheet's box is about one fifth of a phone screen: font sizes are
    // relative to it like they are to the canvas.
    final fontSize = (shown.sizeFraction * _height * 4).clamp(10.0, 56.0);
    final size = OverlayTextLayout.measure(shown, fontSize);
    return Container(
      height: _height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF55595F),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: CustomPaint(
          size: size,
          painter: OverlayTextPainter(shown, fontSize),
        ),
      ),
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.colors,
    required this.selected,
    required this.onSelected,
    this.allowNone = false,
  });

  final List<int> colors;
  final int? selected;
  final ValueChanged<int?> onSelected;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.primary;
    Widget dot({
      required Color? color,
      required bool isSelected,
      required VoidCallback onTap,
      required String label,
    }) {
      return Semantics(
        label: label,
        button: true,
        selected: isSelected,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? outline : const Color(0x66808080),
                width: isSelected ? 3 : 1,
              ),
            ),
            child: color == null ? const Icon(Icons.block, size: 18) : null,
          ),
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        if (allowNone)
          dot(
            color: null,
            isSelected: selected == null,
            onTap: () => onSelected(null),
            label: 'Sin fondo',
          ),
        for (final color in colors)
          dot(
            color: Color(color),
            isSelected: selected == color,
            onTap: () => onSelected(color),
            label: 'Color',
          ),
      ],
    );
  }
}
