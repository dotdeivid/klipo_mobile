import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/media_picker/media_access.dart';
import '../core/memory/memory_pressure.dart';
import '../core/media_picker/media_selector.dart';
import '../home/presentation/home_screen.dart';
import '../settings/application/theme_mode_controller.dart';
import 'theme.dart';

class KlipoApp extends ConsumerStatefulWidget {
  const KlipoApp({super.key});

  @override
  ConsumerState<KlipoApp> createState() => _KlipoAppState();
}

class _KlipoAppState extends ConsumerState<KlipoApp> {
  @override
  void initState() {
    super.initState();
    // Registers the memory-pressure observer for the whole app.
    ref.read(memoryPressureProvider);
    // Once, at the first launch: the media permission is asked right after
    // the first frame and never again.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(mediaAccessGateProvider).askOnce(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: klipoNavigatorKey,
      title: 'Klipo',
      debugShowCheckedModeBanner: false,
      theme: klipoTheme,
      darkTheme: klipoDarkTheme,
      themeMode: ref.watch(themeModeProvider),
      home: const HomeScreen(),
    );
  }
}
