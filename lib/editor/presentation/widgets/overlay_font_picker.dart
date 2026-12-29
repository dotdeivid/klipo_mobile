import 'package:material_ui/material_ui.dart';

import '../../domain/overlay.dart';
import 'category_tab.dart';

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
String overlayFontLabel(OverlayFont font) => _fontLabels[font] ?? font.family;

/// The fonts an overlay text can use, by group: a row of group tabs and the
/// chosen group's fonts, each written in itself. Opens on the group of
/// [selected].
class OverlayFontPicker extends StatefulWidget {
  const OverlayFontPicker({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final OverlayFont selected;
  final ValueChanged<OverlayFont> onSelected;

  @override
  State<OverlayFontPicker> createState() => _OverlayFontPickerState();
}

class _OverlayFontPickerState extends State<OverlayFontPicker> {
  late OverlayFontGroup _group = widget.selected.group;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChipRow(
        children: [
          for (final group in OverlayFontGroup.values)
            CategoryTab(
              label: _groupLabels[group]!,
              selected: _group == group,
              onTap: () => setState(() => _group = group),
            ),
        ],
      ),
      const SizedBox(height: 4),
      ChipRow(
        children: [
          for (final font in OverlayFont.values)
            if (font.group == _group)
              ChoiceChip(
                label: Text(
                  overlayFontLabel(font),
                  style: TextStyle(fontFamily: font.family),
                ),
                selected: widget.selected == font,
                onSelected: (_) => widget.onSelected(font),
              ),
        ],
      ),
    ],
  );
}

/// One line of chips that scrolls sideways when it does not fit.
class ChipRow extends StatelessWidget {
  const ChipRow({required this.children, super.key});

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
