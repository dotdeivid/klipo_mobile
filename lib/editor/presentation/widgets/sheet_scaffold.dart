import 'package:material_ui/material_ui.dart';

import '../../../app/spacing.dart';

/// The frame of a tool panel: safe area, the shared padding and an optional
/// header with [title] on the left and [trailing] on the right.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    this.title,
    this.trailing,
    this.headerGap = 0,
    this.scrollable = false,
    this.padding = Spacing.sheet,
    required this.children,
  });

  /// Heading of the panel; none when the panel starts with its own control.
  final String? title;

  /// At the end of the header row (a value, a button).
  final Widget? trailing;

  /// Space between the header and [children].
  final double headerGap;

  /// Whether the panel scrolls (for tall panels, under the keyboard).
  final bool scrollable;

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: padding,
      child: SizedBox(
        // Full width, so the content hugs the left edge in every state.
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  Text(title!, style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  ?trailing,
                ],
              ),
              if (headerGap > 0) SizedBox(height: headerGap),
            ],
            ...children,
          ],
        ),
      ),
    );
    return SafeArea(
      child: scrollable ? SingleChildScrollView(child: content) : content,
    );
  }
}
