import 'package:material_ui/material_ui.dart';

import '../../application/overlay_text_layout.dart';
import '../../domain/overlay.dart';
import 'overlay_font_picker.dart';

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

const minTextSize = 0.03;
const maxTextSize = 0.15;

/// How an overlay text looks: the part of a text that [TextStyleControls]
/// edits, shared by the texts and the lyrics.
typedef TextLook = ({
  OverlayFont font,
  OverlayWeight weight,
  double sizeFraction,
  int color,
  int? background,
});

/// The style of an overlay text: font, weight, size, color and, when
/// [withBackground], a background box. Every change gives the whole new
/// [look] to [onChanged].
class TextStyleControls extends StatelessWidget {
  const TextStyleControls({
    required this.look,
    required this.onChanged,
    this.withBackground = true,
    super.key,
  });

  final TextLook look;
  final ValueChanged<TextLook> onChanged;
  final bool withBackground;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelLarge;
    final (:font, :weight, :sizeFraction, :color, :background) = look;
    TextLook copy({
      OverlayFont? font,
      OverlayWeight? weight,
      double? sizeFraction,
      int? color,
      int? Function()? background,
    }) => (
      font: font ?? look.font,
      weight: weight ?? look.weight,
      sizeFraction: sizeFraction ?? look.sizeFraction,
      color: color ?? look.color,
      background: background != null ? background() : look.background,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverlayFontPicker(
          selected: font,
          onSelected: (font) => onChanged(copy(font: font)),
        ),
        const SizedBox(height: 8),
        OverlayWeightPicker(
          font: font,
          selected: weight,
          onSelected: (weight) => onChanged(copy(weight: weight)),
        ),
        Row(
          children: [
            const Icon(Icons.format_size, size: 20),
            Expanded(
              child: Slider(
                value: sizeFraction.clamp(minTextSize, maxTextSize),
                min: minTextSize,
                max: maxTextSize,
                onChanged: (value) => onChanged(copy(sizeFraction: value)),
              ),
            ),
          ],
        ),
        Text('Color', style: label),
        const SizedBox(height: 6),
        _Swatches(
          colors: _textColors,
          selected: color,
          onSelected: (color) => onChanged(copy(color: color)),
        ),
        if (withBackground) ...[
          const SizedBox(height: 12),
          Text('Fondo', style: label),
          const SizedBox(height: 6),
          _Swatches(
            colors: _backgroundColors,
            selected: background,
            onSelected: (color) => onChanged(copy(background: () => color)),
            allowNone: true,
          ),
        ],
      ],
    );
  }
}

/// Normal, Negrita or Extra, each written in [font] at its weight.
class OverlayWeightPicker extends StatelessWidget {
  const OverlayWeightPicker({
    required this.font,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final OverlayFont font;
  final OverlayWeight selected;
  final ValueChanged<OverlayWeight> onSelected;

  static String labelOf(OverlayWeight weight) => switch (weight) {
    OverlayWeight.regular => 'Normal',
    OverlayWeight.bold => 'Negrita',
    OverlayWeight.black => 'Extra',
  };

  @override
  Widget build(BuildContext context) => SegmentedButton<OverlayWeight>(
    showSelectedIcon: false,
    segments: [
      for (final weight in OverlayWeight.values)
        ButtonSegment(
          value: weight,
          label: Text(
            labelOf(weight),
            style: overlayWeightStyle(weight).copyWith(fontFamily: font.family),
          ),
        ),
    ],
    selected: {selected},
    onSelectionChanged: (chosen) => onSelected(chosen.first),
  );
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
