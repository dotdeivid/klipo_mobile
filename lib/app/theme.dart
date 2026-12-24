import 'package:material_ui/material_ui.dart';

const _accent = Color(0xFF00C2A8);

final ThemeData klipoDarkTheme = ThemeData(
  brightness: Brightness.dark,
  colorScheme: ColorScheme.fromSeed(
    seedColor: _accent,
    brightness: Brightness.dark,
    surface: const Color(0xFF121212),
  ),
  scaffoldBackgroundColor: const Color(0xFF000000),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFF000000),
    elevation: 0,
  ),
);
