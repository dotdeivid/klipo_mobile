import 'package:material_ui/material_ui.dart';

const _accent = Color(0xFF00A88F);

/// Light gray around the editor, so the black canvas stands out.
const _lightBackground = Color(0xFFE4E5E7);

/// Dark gray, not black: the black canvas must still stand out.
const _darkBackground = Color(0xFF2B2D31);

final ThemeData klipoTheme = _theme(Brightness.light, _lightBackground);

final ThemeData klipoDarkTheme = _theme(Brightness.dark, _darkBackground);

ThemeData _theme(Brightness brightness, Color background) => ThemeData(
  brightness: brightness,
  colorScheme: ColorScheme.fromSeed(
    seedColor: _accent,
    brightness: brightness,
    surface: background,
  ),
  scaffoldBackgroundColor: background,
  // In the dark theme cards are lighter than the background, so the black
  // canvas shapes on them stay visible.
  cardTheme: CardThemeData(
    color: brightness == Brightness.dark ? const Color(0xFF3C3F44) : null,
  ),
  appBarTheme: AppBarTheme(
    backgroundColor: background,
    elevation: 0,
    scrolledUnderElevation: 0,
  ),
);
