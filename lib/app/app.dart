import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../home/presentation/home_screen.dart';
import '../settings/application/theme_mode_controller.dart';
import 'theme.dart';

class KlipoApp extends ConsumerWidget {
  const KlipoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Klipo',
      debugShowCheckedModeBanner: false,
      theme: klipoTheme,
      darkTheme: klipoDarkTheme,
      themeMode: ref.watch(themeModeProvider),
      home: const HomeScreen(),
    );
  }
}
