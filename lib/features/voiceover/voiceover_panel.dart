import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/async/fire_and_log.dart';
import '../../core/features/ui/feature_registry.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/media_time.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';
import '../../settings/application/settings_store_provider.dart';
import 'voiceover_ports.dart';
import 'voiceover_session.dart';

/// Where the switch "Agregar subtítulos" is remembered.
const _captionsKey = 'voiceoverCaptions';

/// What a recording left: the audio added, and whether to caption it.
typedef _Recorded = ({String audioId, bool captions});

/// Opens the recording panel over the editor (the preview stays visible).
/// With "Agregar subtítulos" on, the recording gets its captions once added
/// (when a feature provides them).
Future<void> showVoiceoverPanel(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final recorded = await showEditorPanel<_Recorded>(
    context,
    builder: (context) => const _VoiceoverPanel(),
  );
  final creator = ref.read(featureRegistryProvider).captionCreator;
  if (recorded == null || !recorded.captions || creator == null) return;
  // Where it landed: an audio in the way moves it.
  final project = ref.read(editorProvider).project;
  final audio = project.audios
      .where((a) => a.id == recorded.audioId)
      .firstOrNull;
  if (audio == null || !context.mounted) return;
  // Pushed past the video's end it is not exported: nothing to caption.
  if (audio.timelineStartUs >= project.durationUs) {
    showEditorMessage(
      context,
      'La grabación quedó después del final del video: sin subtítulos.',
    );
    return;
  }
  await creator.add(context, ref, audio);
}

/// The editor's preview as the [VoiceoverSession] sees it.
class EditorVoiceoverPlayback implements VoiceoverPlayback {
  EditorVoiceoverPlayback(this._ref) {
    _subscription = _ref.listenManual(
      playbackProvider.select((state) => state.isPlaying),
      (previous, next) {
        if (previous == true && !next) _stopped.add(null);
      },
    );
  }

  /// Longest wait for the player to start moving.
  static const _startTimeout = Duration(seconds: 2);

  final WidgetRef _ref;
  final _stopped = StreamController<void>.broadcast(sync: true);
  late final ProviderSubscription<bool> _subscription;

  PlaybackController get _controller => _ref.read(playbackProvider.notifier);

  @override
  TimelineUs get positionUs => _ref.read(playbackPositionProvider);

  @override
  TimelineUs get videoEndUs => _ref.read(editorProvider).project.durationUs;

  @override
  Stream<void> get stopped => _stopped.stream;

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> play() async {
    final fromUs = positionUs;
    final moved = Completer<void>();
    final subscription = _ref.listenManual(playbackPositionProvider, (_, us) {
      if (us != fromUs && !moved.isCompleted) moved.complete();
    });
    try {
      await _controller.play();
      await moved.future.timeout(_startTimeout, onTimeout: () {});
    } finally {
      subscription.close();
    }
  }

  @override
  void silence() => _controller.silencePreview();

  @override
  void restoreSound() => _controller.restorePreview();

  void dispose() {
    _subscription.close();
    _stopped.close();
  }
}

class _VoiceoverPanel extends ConsumerStatefulWidget {
  const _VoiceoverPanel();

  @override
  ConsumerState<_VoiceoverPanel> createState() => _VoiceoverPanelState();
}

class _VoiceoverPanelState extends ConsumerState<_VoiceoverPanel> {
  late final EditorVoiceoverPlayback _playback;
  late final VoiceoverSession _session;
  String? _recordedId;

  /// "Agregar subtítulos", as last left; null without captions to add.
  bool? _captions;

  @override
  void initState() {
    super.initState();
    final native = ref.read(nativeVoiceoverProvider);
    _playback = EditorVoiceoverPlayback(ref);
    _session = VoiceoverSession(
      permission: native,
      recorder: native,
      playback: _playback,
      audioNames: () =>
          ref.read(editorProvider).project.audios.map((a) => a.name),
      onRecorded: (clip, startUs) {
        _recordedId = clip.id;
        ref.read(editorProvider.notifier).audios.addAudioAt(clip, startUs);
      },
    )..addListener(_onChanged);
    if (ref.read(featureRegistryProvider).captionCreator != null) {
      unawaited(
        ref.read(settingsStoreProvider).readFlag(_captionsKey).then((on) {
          // The user's own toggle, if any, wins over the saved choice.
          if (mounted && _captions == null) setState(() => _captions = on);
        }),
      );
    }
  }

  void _onChanged() {
    if (_session.value.phase == VoiceoverPhase.done && mounted) {
      final id = _recordedId;
      Navigator.of(context).maybePop<_Recorded>(
        id == null ? null : (audioId: id, captions: _captions ?? false),
      );
    }
  }

  void _setCaptions(bool on) {
    setState(() => _captions = on);
    fireAndLog(
      ref.read(settingsStoreProvider).writeFlag(_captionsKey, on),
      'Save the captions choice',
    );
  }

  @override
  void dispose() {
    _session
      ..removeListener(_onChanged)
      ..dispose();
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SheetScaffold(
      children: [
        Center(
          child: ValueListenableBuilder<VoiceoverState>(
            valueListenable: _session,
            builder: (context, state, _) => _Body(
              state: state,
              startUs: _session.startUs,
              onStart: _session.start,
              onStop: _session.stop,
              onCancel: () async {
                await _session.cancel();
              },
              onOpenSettings: _session.openSettings,
              captions: _captions,
              onCaptions: _setCaptions,
            ),
          ),
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.state,
    required this.startUs,
    required this.onStart,
    required this.onStop,
    required this.onCancel,
    required this.onOpenSettings,
    required this.captions,
    required this.onCaptions,
  });

  final VoiceoverState state;
  final TimelineUs startUs;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onCancel;
  final VoidCallback onOpenSettings;
  final bool? captions;
  final ValueChanged<bool> onCaptions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final recording = state.phase == VoiceoverPhase.recording;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Voz en off', style: theme.textTheme.titleMedium),
        const SizedBox(height: 16),
        SizedBox(
          height: 88,
          child: Center(
            child: switch (state.phase) {
              VoiceoverPhase.counting => Text(
                '${state.countdown}',
                style: theme.textTheme.displayMedium,
              ),
              VoiceoverPhase.recording => _Elapsed(startUs: startUs),
              VoiceoverPhase.saving => const CircularProgressIndicator(),
              _ => IconButton.filled(
                tooltip: 'Grabar',
                iconSize: 40,
                style: IconButton.styleFrom(
                  minimumSize: const Size(80, 80),
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                icon: const Icon(Icons.mic),
                onPressed: onStart,
              ),
            },
          ),
        ),
        const SizedBox(height: 12),
        if (state.message != null) ...[
          Text(
            state.message!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
          ),
          if (state.canOpenSettings)
            TextButton(
              onPressed: onOpenSettings,
              child: const Text('Abrir ajustes'),
            ),
        ] else if (state.phase == VoiceoverPhase.idle)
          Text(
            'Se reproduce el video desde el cursor mientras grabás. '
            'Usá auriculares para evitar el eco.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        if (captions != null && state.phase == VoiceoverPhase.idle)
          SwitchListTile(
            value: captions!,
            onChanged: onCaptions,
            secondary: const Icon(Icons.closed_caption_outlined),
            title: const Text('Agregar subtítulos'),
            subtitle: const Text('Al terminar, transcribí lo que dijiste'),
          ),
        if (recording)
          FilledButton.icon(
            onPressed: onStop,
            icon: const Icon(Icons.stop),
            label: const Text('Detener'),
          ),
        if (state.phase == VoiceoverPhase.counting || recording)
          TextButton(onPressed: onCancel, child: const Text('Cancelar')),
      ],
    );
  }
}

/// Time recorded so far: how far the preview has played from where it began.
class _Elapsed extends ConsumerWidget {
  const _Elapsed({required this.startUs});

  final TimelineUs startUs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsed = ref.watch(playbackPositionProvider) - startUs;
    final seconds = elapsed.max(TimelineUs.zero).us ~/ 1000000;
    final text =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.fiber_manual_record,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(width: 8),
        Text(text, style: Theme.of(context).textTheme.displaySmall),
      ],
    );
  }
}
