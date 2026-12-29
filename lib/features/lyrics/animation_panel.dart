import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/domain/clip.dart';
import 'domain/lyrics_style.dart';
import '../../editor/presentation/audio_picker.dart';
import 'lrclib_client.dart';
import 'lyrics_search_field.dart';
import 'lyrics_style_preview.dart';

/// What the animation panel adds: lyrics in [style] of [match], in sync
/// with [audio].
typedef LyricsChoice = ({
  LyricsStyle style,
  LyricsMatch match,
  AudioClip audio,
});

/// The "Animación" panel, laid out like the filters and effects: "Ninguno"
/// and one tile per lyrics style with its animated preview. It is offered
/// with nothing selected, since these animations bring their own audio;
/// animations of a selected item would be tools placed on its selection.
/// Choosing a style shows, in the same panel, the song search, the button to
/// pick its audio (unless [audio] is given) and "Listo", which pops with
/// the [LyricsChoice]. The text's look is changed later, with "Editar" on
/// the placed lyrics. It opens at once and checks the connection meanwhile:
/// offline, the styles show a crossed wifi and tapping one calls
/// [onOffline].
class AnimationPanel extends ConsumerStatefulWidget {
  const AnimationPanel({required this.onOffline, this.audio, super.key});

  static const tileSide = 84.0;

  final VoidCallback onOffline;

  /// The audio the lyrics go with, when it is already on the timeline: the
  /// panel then asks only for the style and the song.
  final AudioClip? audio;

  /// The style names stay in English.
  static String labelOf(LyricsStyle style) => switch (style) {
    LyricsStyle.block => 'Block',
    LyricsStyle.typewriter => 'Typewriter',
    LyricsStyle.teleprompter => 'Teleprompter',
    LyricsStyle.wheel => 'Wheel',
  };

  @override
  ConsumerState<AnimationPanel> createState() => _AnimationPanelState();
}

class _AnimationPanelState extends ConsumerState<AnimationPanel> {
  LyricsStyle? _style;
  LyricsMatch? _match;
  late AudioClip? _audio = widget.audio;

  /// Assumed until the check says otherwise, so the panel never waits.
  bool _online = true;

  @override
  void initState() {
    super.initState();
    ref.read(lyricsSearchProvider).reachable().then((online) {
      if (mounted && online != _online) setState(() => _online = online);
    });
  }

  Future<void> _pickAudio() async {
    final audios = await pickAudios(context, ref);
    if (!mounted || audios == null || audios.isEmpty) return;
    setState(() => _audio = audios.first);
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final match = _match;
    final audio = _audio;
    // Scrolls so the keyboard never pushes it past the screen.
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Animación', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                AnimationTile(
                  label: 'Ninguno',
                  selected: style == null,
                  onTap: () => setState(() => _style = null),
                  child: Icon(
                    Icons.block,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                for (final s in LyricsStyle.values)
                  AnimationTile(
                    label: AnimationPanel.labelOf(s),
                    selected: style == s,
                    offline: !_online,
                    onTap: _online
                        ? () => setState(() => _style = s)
                        : widget.onOffline,
                    // Offline, or once a style is chosen (the keyboard
                    // may be up), only the chosen one plays.
                    child: LyricsStylePreview(
                      style: s,
                      animate: _online && (style == null || style == s),
                    ),
                  ),
              ],
            ),
            if (style != null) ...[
              const SizedBox(height: 16),
              LyricsSearchField(
                selected: match,
                onSelected: (m) => setState(() => _match = m),
              ),
              const SizedBox(height: 8),
              if (widget.audio != null)
                const SizedBox.shrink()
              else if (audio == null)
                OutlinedButton.icon(
                  onPressed: _pickAudio,
                  icon: const Icon(Icons.library_music_outlined),
                  label: const Text('Agregar audio'),
                )
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.music_note_outlined),
                  title: Text(audio.name ?? 'Audio', maxLines: 1),
                  trailing: IconButton(
                    tooltip: 'Elegir otro',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _audio = null),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: match == null || audio == null
                    ? null
                    : () => Navigator.pop<LyricsChoice>(context, (
                        style: style,
                        match: match,
                        audio: audio,
                      )),
                child: const Text('Listo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A square tile with its name below, like the filter tiles: a colored
/// border when [selected]; a crossed wifi when [offline].
class AnimationTile extends StatelessWidget {
  const AnimationTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.offline = false,
  });

  final String label;
  final bool selected;
  final bool offline;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodySmall;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: AnimationPanel.tileSide,
        child: Column(
          children: [
            Container(
              width: AnimationPanel.tileSide,
              height: AnimationPanel.tileSide,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? scheme.primary : Colors.transparent,
                  width: 3,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(opacity: offline ? 0.38 : 1, child: child),
                      if (offline)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: Icon(
                            Icons.wifi_off,
                            size: 14,
                            color: scheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text?.copyWith(
                fontWeight: selected ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
