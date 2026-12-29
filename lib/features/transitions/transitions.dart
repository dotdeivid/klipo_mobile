// Optional feature module: the transition between two video clips (a fade
// to black, a zoom or a blur), set from a button the timeline draws at each junction.
//
// The core carries the transition on the outgoing clip and plays it as
// fades (see Clip.transition and ProjectQueries.effectiveFadesAt) or as
// zoom and blur spans (ProjectQueries.transitionSpansAt). This
// module only provides the button and its panel. To remove it: delete this
// folder and its entry in lib/main.dart; projects keep their transitions and
// play them, but they can no longer be edited.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import 'transition_sheet.dart';

final transitionsFeature = KlipoFeature(
  id: 'transitions',
  junctionActions: [
    JunctionAction(
      id: 'transition',
      icon: Icons.add,
      activeIcon: Icons.blur_linear,
      label: 'Transición',
      isActive: (outgoing) => outgoing.transition != null,
      onPressed: (context, ref, outgoing, incoming) =>
          showTransitionSheet(context, ref, outgoing.id),
    ),
  ],
);
