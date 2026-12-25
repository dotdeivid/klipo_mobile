import 'package:material_ui/material_ui.dart';

import '../home/presentation/home_screen.dart';
import 'theme.dart';

class KlipoApp extends StatelessWidget {
  const KlipoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Klipo',
      debugShowCheckedModeBanner: false,
      theme: klipoDarkTheme,
      darkTheme: klipoDarkTheme,
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    );
  }
}
