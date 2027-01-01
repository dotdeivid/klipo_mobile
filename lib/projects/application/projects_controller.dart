import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/async/fire_and_log.dart';
import '../../core/features/contracts/feature_contracts.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_providers.dart';
import '../data/project_repository.dart';
import '../domain/open_project_files.dart';
import '../domain/saved_project.dart';

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  final engine = ref.watch(projectStorageProvider);
  return ProjectRepository(
    () async => Directory(await engine.projectsDirectory()),
    codecs: ref.watch(overlayCodecsProvider),
  );
});

/// The saved projects shown on the home screen, newest first.
class ProjectsController extends AsyncNotifier<List<SavedProject>> {
  @override
  Future<List<SavedProject>> build() async {
    final loaded = await ref.watch(projectRepositoryProvider).loadAll();
    if (!ref.mounted) return loaded.projects;
    // Read when the app starts, before any project is open.
    fireAndLog(_releaseUnusedAccess(loaded.uris), 'Release unused access');
    return loaded.projects;
  }

  Future<void> save(String id, Project project) async {
    final saved = SavedProject(
      id: id,
      updatedAt: DateTime.now(),
      project: project,
    );
    // Not before the initial load ends: it would overwrite this save.
    await _loaded();
    if (!ref.mounted) return;
    await ref.read(projectRepositoryProvider).save(saved);
    if (!ref.mounted) return;
    state = AsyncData([saved, ..._without(id)]);
  }

  /// Deletes the projects with [ids] and gives back what only they used.
  /// They leave the list at once, before their files go.
  Future<void> delete(Set<String> ids) async {
    await _loaded();
    if (!ref.mounted) return;
    state = AsyncData([
      for (final saved in state.value ?? const <SavedProject>[])
        if (!ids.contains(saved.id)) saved,
    ]);
    final repository = ref.read(projectRepositoryProvider);
    for (final id in ids) {
      await repository.delete(id);
      if (!ref.mounted) return;
    }
    fireAndLog(_releaseUnusedAccess(), 'Release unused access');
  }

  /// Completes when the initial load did, even if it failed.
  Future<void> _loaded() async {
    try {
      await future;
    } on Object {
      // The list starts empty; the error is already in the state.
    }
  }

  List<SavedProject> _without(String id) => [
    for (final item in state.value ?? const <SavedProject>[])
      if (item.id != id) item,
  ];

  /// Gives back the read access to picked files, and deletes the saved freeze
  /// frames, no saved project uses. The project open in the editor counts as
  /// used: its debounced save may not have reached the disk yet. [saved] is
  /// the files of the saved projects when the caller already read them.
  Future<void> _releaseUnusedAccess([Set<String>? saved]) async {
    try {
      final onDisk =
          saved ?? await ref.read(projectRepositoryProvider).sourceUris();
      if (onDisk == null || !ref.mounted) return;
      final uris = {...onDisk, ...ref.read(openProjectFilesProvider)()};
      await ref.read(mediaPickerProvider).keepReadAccessOnly(uris);
      // Freeze frames are private files: they go once no project uses them.
      await ref.read(projectStorageProvider).deleteUnusedFrames(uris);
    } on Object catch (error) {
      developer.log('Could not release file access: $error', name: 'klipo');
    }
  }

  /// A new id for a project, safe as a file name.
  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();
}

final projectsProvider =
    AsyncNotifierProvider<ProjectsController, List<SavedProject>>(
      ProjectsController.new,
    );
