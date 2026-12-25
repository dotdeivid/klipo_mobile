import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/domain/project.dart';
import '../../engine/video_engine.dart';
import '../data/project_repository.dart';
import '../domain/saved_project.dart';

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  final engine = ref.watch(videoEngineProvider);
  return ProjectRepository(
    () async => Directory(await engine.projectsDirectory()),
  );
});

/// The saved projects shown on the home screen, newest first.
class ProjectsController extends AsyncNotifier<List<SavedProject>> {
  @override
  Future<List<SavedProject>> build() =>
      ref.watch(projectRepositoryProvider).list();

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
  }

  /// A new id for a project, safe as a file name.
  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();
}

final projectsProvider =
    AsyncNotifierProvider<ProjectsController, List<SavedProject>>(
      ProjectsController.new,
    );
