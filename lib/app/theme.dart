import 'package:material_ui/material_ui.dart';

import 'klipo_colors.dart';

const _accent = Color(0xFF00A88F);

/// Light gray around the editor, so the black canvas stands out.
const _lightBackground = Color(0xFFE4E5E7);

/// Neutral dark gray, not black: the black canvas must still stand out.
const _darkBackground = Color(0xFF1F1F1F);

final ThemeData klipoTheme = _theme(Brightness.light, _lightBackground);

final ThemeData klipoDarkTheme = _theme(Brightness.dark, _darkBackground);

ThemeData _theme(Brightness brightness, Color background) {
  final colors = brightness == Brightness.dark
      ? KlipoColors.dark
      : KlipoColors.light;
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: _accent,
      brightness: brightness,
      surface: background,
    ),
    scaffoldBackgroundColor: background,
    // In the dark theme cards are lighter than the background, so the black
    // canvas shapes on them stay visible.
    cardTheme: CardThemeData(color: colors.card),
    extensions: [colors],
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
  );
}
