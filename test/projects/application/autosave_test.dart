import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/projects/application/projects_controller.dart';
import 'package:klipo_mobile/projects/data/project_repository.dart';
import 'package:klipo_mobile/projects/domain/saved_project.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';

/// Records saves instead of writing files.
class _MemoryRepository implements ProjectRepository {
  final saves = <SavedProject>[];

  @override
  Future<List<SavedProject>> list() async => const [];

  @override
  Future<void> save(SavedProject saved) async => saves.add(saved);

  @override
  Future<void> delete(String id) async {}

  @override
  Future<Set<String>?> sourceUris() async => null;

  @override
  Future<({List<SavedProject> projects, Set<String>? uris})> loadAll() async =>
      (projects: const <SavedProject>[], uris: null);
}

void main() {
  test('saveIfChanged writes new and edited projects only', () async {
    final repository = _MemoryRepository();
    final container = ProviderContainer(
      overrides: [projectRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final clips = [fakeClip(id: 'a'), fakeClip(id: 'b')];

    final cases = <String, (void Function(), int)>{
      'new project is saved': (() => editor.open(Project(clips)), 1),
      'saving again without edits writes nothing': (() {}, 0),
      'selecting is not an edit': (() => editor.toggleSelection('a'), 0),
      'a committed edit is saved': (
        () => editor.clips.deleteSelected(playheadUs: TimelineUs(0)),
        1,
      ),
      'opening a saved project writes nothing': (
        () => editor.open(Project(clips), id: 'kept'),
        0,
      ),
    };
    for (final MapEntry(key: name, value: (act, expectedSaves))
        in cases.entries) {
      final before = repository.saves.length;
      act();
      await editor.saveIfChanged();
      expect(repository.saves.length - before, expectedSaves, reason: name);
    }
    expect(
      repository.saves.map((s) => s.id).toSet(),
      hasLength(1),
      reason: 'later saves of a project reuse its id',
    );
    expect(
      container
          .read(projectsProvider)
          .value
          ?.map((s) => s.project.clips.length),
      [1],
      reason: 'home list shows the latest version once',
    );
  });

  test(
    'a project is saved whatever it holds, but not an untouched new one',
    () async {
      final cases = <String, (Project, int)>{
        'untouched new project': (Project(), 0),
        'audio-only project': (
          Project(const [], CanvasFormat.original, false, [fakeAudio()]),
          1,
        ),
        'overlay-only project': (
          Project(const [], CanvasFormat.original, false, const [], [
            fakeOverlay(),
          ]),
          1,
        ),
      };
      for (final MapEntry(key: name, value: (project, expectedSaves))
          in cases.entries) {
        final repository = _MemoryRepository();
        final container = ProviderContainer(
          overrides: [projectRepositoryProvider.overrideWithValue(repository)],
        );
        addTearDown(container.dispose);
        final editor = container.read(editorProvider.notifier)..open(project);
        await editor.saveIfChanged();
        expect(repository.saves, hasLength(expectedSaves), reason: name);
      }
    },
  );
}
