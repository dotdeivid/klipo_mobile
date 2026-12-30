import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/engine_providers.dart';

const _authorUrl = 'https://github.com/dotdeivid';
const _ccByUrl = 'https://creativecommons.org/licenses/by/4.0/';

final _versionProvider = FutureProvider<({String name, int build})>(
  (ref) => ref.watch(appInfoProvider).version(),
);

/// Name, version, author, copyright and open-source licenses of the app.
class KlipoAboutDialog extends ConsumerStatefulWidget {
  const KlipoAboutDialog({super.key});

  @override
  ConsumerState<KlipoAboutDialog> createState() => _KlipoAboutDialogState();
}

class _KlipoAboutDialogState extends ConsumerState<KlipoAboutDialog> {
  late final TapGestureRecognizer _tap = TapGestureRecognizer()
    ..onTap = () => ref.read(appInfoProvider).openUrl(_authorUrl);
  late final TapGestureRecognizer _licenseTap = TapGestureRecognizer()
    ..onTap = () => ref.read(appInfoProvider).openUrl(_ccByUrl);

  @override
  void dispose() {
    _tap.dispose();
    _licenseTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final version = ref.watch(_versionProvider).value;
    final versionText = version == null
        ? ''
        : 'Versión ${version.name} (${version.build})';
    return AlertDialog(
      title: const Text('Klipo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (versionText.isNotEmpty)
            Text(versionText, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          const Text(
            'Editor de video para Android. Solo usa internet para buscar letras de canciones.',
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              text: 'Hecho por ',
              children: [
                TextSpan(
                  text: 'dotdeivid',
                  recognizer: _tap,
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              text: 'Emojis animados: Noto Emoji Animation de Google, bajo licencia ',
              children: [
                TextSpan(
                  text: 'CC BY 4.0',
                  recognizer: _licenseTap,
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Reconocimiento de voz: TinyASR de Telegram, bajo licencia '
            'Apache 2.0.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Text(
            '© 2026 dotdeivid. Todos los derechos reservados.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: 'Klipo',
            applicationVersion: versionText.isEmpty
                ? null
                : '${version!.name} (${version.build})',
          ),
          child: const Text('Licencias de código abierto'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
