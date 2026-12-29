import 'package:material_ui/material_ui.dart';

import '../../../app/klipo_colors.dart';

/// The editor's editing section (timeline, side panel), painted a step
/// stronger than the background the preview and the toolbar sit on, so the
/// three sections read apart.
///
/// The section's surface is the panel color, so whatever blends into the
/// background inside it (the cut shade, the playhead's grip) still matches.
class EditSection extends StatelessWidget {
  const EditSection({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final panel = KlipoColors.of(context).editPanel;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(surface: panel),
        scaffoldBackgroundColor: panel,
      ),
      child: ColoredBox(color: panel, child: child),
    );
  }
}
