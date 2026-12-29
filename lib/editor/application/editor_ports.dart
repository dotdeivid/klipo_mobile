import 'package:flutter_riverpod/misc.dart' show Override;

import '../../projects/domain/open_project_files.dart';
import '../../projects/domain/project_uris.dart';
import 'editor_controller.dart';

/// What the editor provides to the layers below it (they declare the port,
/// the app wires it in `main.dart`): today, the files of the open project.
final List<Override> editorPortOverrides = [
  openProjectFilesProvider.overrideWith(
    (ref) =>
        () => sourceUrisOf(ref.read(editorProvider).project),
  ),
];
