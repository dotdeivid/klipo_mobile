import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';
import 'package:klipo_mobile/projects/data/project_repository.dart';
import 'package:klipo_mobile/projects/domain/saved_project.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('repository keeps projects newest first and skips bad files', () async {
    final directory = await Directory.systemTemp.createTemp('klipo_projects');
    addTearDown(() => directory.delete(recursive: true));
    final repository = ProjectRepository(() async => directory);

    const placed = ClipTransform(
      scale: 1.5,
      rotationDegrees: 90,
      offsetX: -0.25,
      offsetY: 0.1,
    );
    final edited =
        Project([
              fakeClip(id: 'a', sourceUri: 'content://a'),
            ], CanvasFormat.portrait9x16)
            .splitAt(4000000, newId: () => 'b')
            .trimEnd('b', 8000000)
            .setTransform('b', placed);
    await repository.save(
      SavedProject(id: 'old', updatedAt: DateTime(2026, 1, 1), project: edited),
    );
    await repository.save(
      SavedProject(
        id: 'new',
        updatedAt: DateTime(2026, 2, 1),
        project: Project([fakeClip(id: 'x')]),
      ),
    );
    final cases = <String, String>{
      'not json': '{',
      'missing fields': '{"version": 1}',
      'newer version': '{"version": 99}',
      'invalid range':
          '{"version":1,"id":"r","updatedAt":"2026-01-01T00:00:00Z",'
          '"canvas":"square","clips":[{"id":"c","sourceUri":"u",'
          '"sourceDurationUs":10,"sourceAspectRatio":1,"startUs":5,"endUs":2,'
          '"limitStartUs":0,"limitEndUs":10}]}',
    };
    var n = 0;
    for (final content in cases.values) {
      await File('${directory.path}/bad${n++}.json').writeAsString(content);
    }

    final listed = await repository.list();
    expect(listed.map((p) => p.id), ['new', 'old'], reason: 'bad files skip');
    final restored = listed.last.project;
    expect(restored.canvas, CanvasFormat.portrait9x16);
    expect(restored.clips, edited.clips, reason: 'ranges and transforms');

    await repository.delete('new');
    expect((await repository.list()).map((p) => p.id), ['old']);
    expect(
      () => repository.save(
        SavedProject(id: '../x', updatedAt: DateTime(2026), project: edited),
      ),
      throwsArgumentError,
      reason: 'ids cannot leave the directory',
    );
  });
}
