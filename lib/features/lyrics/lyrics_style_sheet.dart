import 'package:material_ui/material_ui.dart';

import '../../editor/presentation/widgets/editor_panel.dart';
import 'animation_panel.dart';
import 'domain/lyrics_content.dart';
import 'domain/lyrics_style.dart';
import 'lyrics_style_preview.dart';

/// The animations placed lyrics [current] can take: one tile per style, in
/// their font and weight, the current one marked. Tapping one returns it;
/// null when dismissed.
Future<LyricsStyle?> showLyricsStyleSheet(
  BuildContext context,
  LyricsContent current,
) => showEditorPanel<LyricsStyle>(
  context,
  builder: (panel) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Animación', style: Theme.of(panel).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final style in LyricsStyle.values)
                AnimationTile(
                  label: AnimationPanel.labelOf(style),
                  selected: style == current.style,
                  onTap: () => Navigator.pop(panel, style),
                  child: LyricsStylePreview(
                    style: style,
                    font: current.withStyle(style).font,
                    weight: current.withStyle(style).weight,
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  ),
);
