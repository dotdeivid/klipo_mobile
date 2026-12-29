import 'dart:async';
import 'dart:developer' as developer;

import '../domain/project.dart';

/// Writes the project being edited: debounced after each committed edit and
/// on demand. Knows nothing about the editor state: [present] reads the
/// committed project and [save] persists it under its id.
class AutosaveController {
  AutosaveController({required this.present, required this.save});

  /// How long after the last edit the project is saved.
  static const delay = Duration(milliseconds: 1500);

  final Project Function() present;
  final Future<void> Function(String id, Project project) save;

  Timer? _timer;
  String? _projectId;

  /// Last version written to disk; null until the first save.
  Project? _savedProject;

  /// Starts tracking [project]. A saved one passes its [id]; a new one gets
  /// [newId] and is written on the first [saveIfChanged].
  void open(Project project, {String? id, required String Function() newId}) {
    _projectId = id ?? newId();
    _savedProject = id == null ? null : project;
  }

  /// Restarts the debounce when the committed project changed.
  void onPresentChanged(Project? previous, Project next) {
    if (previous != null && identical(previous, next)) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      saveIfChanged().catchError((Object error) {
        developer.log('Autosave failed: $error', name: 'klipo');
      });
    });
  }

  /// Saves the committed project unless it is unchanged since it was opened
  /// or last saved. A trim in progress is not saved: only committed edits.
  Future<void> saveIfChanged() async {
    final id = _projectId;
    final project = present();
    if (id == null || identical(project, _savedProject)) return;
    // Rule: save whenever the project differs from the saved one, whatever
    // it holds (audio-only and overlay-only projects count). The one thing
    // never written is a new project nobody has put anything in yet.
    final untouchedNew =
        _savedProject == null &&
        project.clips.isEmpty &&
        project.audios.isEmpty &&
        project.overlays.isEmpty;
    if (untouchedNew) return;
    await save(id, project);
    // Another project may have been opened while writing.
    if (_projectId == id) _savedProject = project;
  }

  void dispose() => _timer?.cancel();
}
