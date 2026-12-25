import 'package:material_ui/material_ui.dart';

import '../../editor/application/overlay_text_layout.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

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

const _groupLabels = {
  OverlayFontGroup.basic: 'Básicas',
  OverlayFontGroup.modern: 'Modernas',
  OverlayFontGroup.futuristic: 'Futuristas',
  OverlayFontGroup.comic: 'Cómic',
  OverlayFontGroup.elegant: 'Serias',
  OverlayFontGroup.handwriting: 'Escritura',
  OverlayFontGroup.retro: 'Retro',
};

/// What the picker shows for [font]: the bundled ones go by their own name.
String _fontLabel(OverlayFont font) => _fontLabels[font] ?? font.family;

const _minSize = 0.03;
const _maxSize = 0.15;

/// Lets the user write a text and style it: font, size, color and an optional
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
  )..addListener(() => setState(() {}));
  late TextContent _style = widget.initial ?? const TextContent(text: '');
  late OverlayFontGroup _group = _style.font.group;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  TextContent get _content => _style.copyWith(text: _text.text);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onChanged?.call(_content);
  }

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
                // Only a new, empty text needs the keyboard at once: editing
                // often just changes the style, and the keyboard moves it all.
                autofocus: widget.initial == null,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Escribí un texto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              _ChipRow(
                children: [
                  for (final group in OverlayFontGroup.values)
                    _GroupTab(
                      label: _groupLabels[group]!,
                      selected: _group == group,
                      onTap: () => setState(() => _group = group),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              _ChipRow(
                children: [
                  for (final font in OverlayFont.values)
                    if (font.group == _group)
                      ChoiceChip(
                        label: Text(
                          _fontLabel(font),
                          style: TextStyle(fontFamily: font.family),
                        ),
                        selected: _style.font == font,
                        onSelected: (_) => setState(
                          () => _style = _style.copyWith(font: font),
                        ),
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

/// One line of chips that scrolls sideways when it does not fit.
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(right: 8), child: child),
        ],
      ),
    );
  }
}

/// A font category as plain text, like a tab: the chosen one is bright and
/// underlined, the rest dimmed, so they do not read as fonts to pick.
class _GroupTab extends StatelessWidget {
  const _GroupTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? scheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
