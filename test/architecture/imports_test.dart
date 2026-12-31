import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One import or export of a source file, resolved to a path under `lib/`
/// (or to the package/SDK URI when it is not one of the app's files).
typedef _Import = ({String from, String target});

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

List<_Import> _importsOfLib() {
  final imports = <_Import>[];
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    if (file.path.endsWith('.g.dart')) continue;
    final from = file.path.replaceAll('\\', '/').substring('lib/'.length);
    for (final match in _directive.allMatches(file.readAsStringSync())) {
      final uri = match.group(1)!;
      final String target;
      if (uri.startsWith('package:klipo_mobile/')) {
        target = uri.substring('package:klipo_mobile/'.length);
      } else if (uri.contains(':')) {
        target = uri; // dart: and other packages
      } else {
        target = Uri.parse(from).resolve(uri).path;
      }
      imports.add((from: from, target: target));
    }
  }
  return imports;
}

String? _feature(String path) =>
    path.startsWith('features/') ? path.split('/')[1] : null;

void main() {
  test('the layers only import in the allowed direction', () {
    final imports = _importsOfLib();
    expect(imports, isNotEmpty);

    // name: whether the import breaks the rule.
    final rules = <String, bool Function(_Import i)>{
      'a feature imports another feature': (i) {
        final from = _feature(i.from);
        final to = _feature(i.target);
        return from != null && to != null && from != to;
      },
      'core, editor, projects or export import a feature': (i) =>
          const [
            'core/',
            'editor/',
            'projects/',
            'export/',
          ].any(i.from.startsWith) &&
          i.target.startsWith('features/'),
      'home or settings import a feature': (i) =>
          (i.from.startsWith('home/') || i.from.startsWith('settings/')) &&
          i.target.startsWith('features/'),
      'the export or the core import the theme controller for the store': (i) =>
          (i.from.startsWith('export/') || i.from.startsWith('core/')) &&
          i.target == 'settings/application/theme_mode_controller.dart',
      'projects or the export logic import the UI contributions': (i) =>
          (i.from.startsWith('projects/') ||
              i.from.startsWith('export/domain/') ||
              i.from.startsWith('export/application/')) &&
          i.target.startsWith('core/features/ui/'),
      'the native engine wire messages leak out of lib/engine': (i) =>
          !i.from.startsWith('engine/') &&
          i.target.startsWith('engine/generated/'),
      'speech imports a feature, the editor, home or UI': (i) =>
          i.from.startsWith('speech/') &&
          (const [
                'features/',
                'editor/',
                'home/',
                'settings/',
              ].any(i.target.startsWith) ||
              i.target.startsWith('package:material_ui/')),
      'the speech wire messages leak out of lib/speech': (i) =>
          !i.from.startsWith('speech/') &&
          i.target.startsWith('speech/generated/'),
      'the contracts import Flutter UI or the UI contributions': (i) =>
          i.from.startsWith('core/features/contracts/') &&
          (i.target.startsWith('package:flutter/') ||
              i.target.startsWith('package:material_ui/') ||
              i.target.startsWith('core/features/ui/')),
    };

    final broken = [
      for (final MapEntry(key: rule, value: breaks) in rules.entries)
        for (final i in imports)
          if (breaks(i)) '$rule: ${i.from} -> ${i.target}',
    ];
    expect(broken, isEmpty, reason: broken.join('\n'));
  });
}
