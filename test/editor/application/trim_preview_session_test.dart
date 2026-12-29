import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/trim_rules.dart';
import 'package:klipo_mobile/editor/application/trim_preview_session.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/project.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('a ramped clip previews its whole range at 1x, edges linear', () {
    // Source 0..10 s trimmed to 2..8 s, with ramps on both ends.
    final ramped = fakeClip(id: 'a', startUs: 2000000, endUs: 8000000).copyWith(
      speed: const ClipSpeed(
        rampInUs: 1000000,
        rampInSpeed: 2,
        rampOutUs: 1000000,
        rampOutSpeed: 2,
      ),
    );
    final project = Project([ramped]);
    final session = TrimPreviewSession();

    for (final (edge, edgeUs, offsetUs) in [
      (TrimEdge.end, 9000000, 8999000), // dragged outward past the old end
      (TrimEdge.start, 500000, 500000), // dragged outward past the old start
    ]) {
      final trim = TrimRules.begin(project, 'a', edge)!;
      final begun = session.begin(trim, TimelineUs(0));
      final expanded = begun.plan.items.single;
      expect(expanded.startUs, 0, reason: edge.name);
      expect(expanded.endUs, 10000000, reason: edge.name);
      expect(
        begun.plan.items.single.speed.hasRamps,
        isFalse,
        reason: '${edge.name}: the expanded item plays at 1x',
      );
      final draft = TrimRules.draftAt(trim, SourceUs(edgeUs));
      expect(
        session.edgeLocation(trim, draft).offsetUs,
        offsetUs,
        reason: '${edge.name}: source offset from limitStartUs',
      );
    }
  });
}
