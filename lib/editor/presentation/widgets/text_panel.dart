import 'package:material_ui/material_ui.dart';

import 'text_style_controls.dart';

/// The panel that styles an overlay text: a title, a [preview] in a gray
/// box of [TextPanel.previewHeight], the [text] field (left out when null:
/// lyrics bring their own words, and the box grows into its room), the
/// style controls and "Listo", which
/// gives the look to [onDone]. Texts and lyrics share it, so both are styled
/// the same way.
class TextPanel extends StatefulWidget {
  const TextPanel({
    required this.title,
    required this.initial,
    required this.preview,
    required this.onDone,
    this.text,
    this.autofocus = false,
    this.onChanged,
    super.key,
  });

  /// Height of the preview box; font sizes in it are relative to it like
  /// they are to the canvas (see [previewFontSize]).
  static const previewHeight = 84.0;

  /// The font size that shows [sizeFraction] in the preview box: the box is
  /// about one fifth of a phone screen.
  static double previewFontSize(double sizeFraction) =>
      (sizeFraction * previewHeight * 4).clamp(10.0, 56.0);

  final String title;
  final TextLook initial;

  /// What the box shows for a look; rebuilt as the [text] is typed too.
  final Widget Function(TextLook look) preview;

  final TextEditingController? text;

  /// Opens the keyboard at once (a new, empty text).
  final bool autofocus;

  /// Every change of style, for the preview over the video.
  final ValueChanged<TextLook>? onChanged;
  final ValueChanged<TextLook> onDone;

  @override
  State<TextPanel> createState() => _TextPanelState();
}

/// The height the text field takes (one line, outlined).
const _fieldHeight = 56.0;

class _TextPanelState extends State<TextPanel> {
  late TextLook _look = widget.initial;

  void _restyle(TextLook look) {
    setState(() => _look = look);
    widget.onChanged?.call(look);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    // Only the preview and "Listo" follow the typing, so a keystroke does
    // not rebuild the whole panel.
    Widget followingText(Widget Function() build) => text == null
        ? build()
        : ListenableBuilder(listenable: text, builder: (_, _) => build());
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
                widget.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Container(
                // Without a field to write, the box takes its room too.
                height: text == null
                    ? TextPanel.previewHeight + 12 + _fieldHeight
                    : TextPanel.previewHeight,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF55595F),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: followingText(() => widget.preview(_look)),
              ),
              const SizedBox(height: 12),
              if (text != null) ...[
                TextField(
                  controller: text,
                  autofocus: widget.autofocus,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Escribí un texto',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextStyleControls(look: _look, onChanged: _restyle),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: followingText(
                  () => FilledButton(
                    onPressed: text != null && text.text.trim().isEmpty
                        ? null
                        : () => widget.onDone(_look),
                    child: const Text('Listo'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
