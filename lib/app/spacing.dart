import 'package:material_ui/material_ui.dart';

/// Layout constants shared by the panels.
abstract final class Spacing {
  /// Padding of the content of a tool panel.
  static const sheet = EdgeInsets.fromLTRB(24, 0, 24, 24);

  /// Same, with the tighter bottom of the scrollable panels.
  static const sheetCompact = EdgeInsets.fromLTRB(24, 0, 24, 16);
}

/// Screen sizes the layout changes at.
abstract final class Breakpoints {
  /// Shortest side, in logical pixels, from which a device is a tablet.
  static const tablet = 600.0;
}
