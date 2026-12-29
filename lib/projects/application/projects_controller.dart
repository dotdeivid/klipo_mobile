import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features/feature_registry.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_providers.dart';
import '../data/project_repository.dart';
import '../domain/saved_project.dart';

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  final engine = ref.watch(projectStorageProvider);
  return ProjectRepository(
    () async => Directory(await engine.projectsDirectory()),
    codecs: ref.watch(featureRegistryProvider).overlayKinds.codecs,
  );
});

/// The saved projects shown on the home screen, newest first.
class ProjectsController extends AsyncNotifier<List<SavedProject>> {
  @override
  Future<List<SavedProject>> build() async {
    final projects = await ref.watch(projectRepositoryProvider).list();
    // Read when the app starts, before any project is open.
    unawaited(_releaseUnusedAccess());
    return projects;
  }

  Future<void> save(String id, Project project) async {
    final saved = SavedProject(
      id: id,
      updatedAt: DateTime.now(),
      project: project,
    );
    await ref.read(projectRepositoryProvider).save(saved);
    final others = [
      for (final item in state.value ?? const <SavedProject>[])
        if (item.id != id) item,
    ];
    state = AsyncData([saved, ...others]);
  }

  Future<void> delete(String id) async {
    await ref.read(projectRepositoryProvider).delete(id);
    state = AsyncData([
      for (final item in state.value ?? const <SavedProject>[])
        if (item.id != id) item,
    ]);
    unawaited(_releaseUnusedAccess());
  }

  /// Gives back the read access to picked files, and deletes the saved freeze
  /// frames, no saved project uses.
  Future<void> _releaseUnusedAccess() async {
    try {
      final uris = await ref.read(projectRepositoryProvider).sourceUris();
      if (uris == null) return;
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
