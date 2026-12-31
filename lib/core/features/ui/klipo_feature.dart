import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../editor/domain/clip.dart';
import '../../../../editor/domain/overlay.dart' as model;
import '../../../../export/domain/export_options.dart';
import '../../../../export/domain/export_resolution.dart';
import '../../media_picker/media_selector.dart';
import 'overlay_kind.dart';

/// What the editor has selected, as far as the tools care.
enum EditorContext {
  idle,
  video,
  audio,
  textOverlay,
  imageOverlay,

  /// An overlay of a kind a feature adds (see [OverlayKind]), or one whose
  /// feature is off.
  overlay,
}

/// The state a tool decides on when the toolbar is built.
class EditorToolContext {
  const EditorToolContext({
    required this.kind,
    required this.idle,
    required this.canDelete,
    this.selectedId,
    this.clip,
    this.overlay,
    this.linkedOverlays = const [],
    this.linkedInSync = true,
  });

  final EditorContext kind;

  /// Nothing is trimmed or being moved and the project is not empty: the
  /// moment edits are allowed.
  final bool idle;
  final bool canDelete;

  /// Id of the selected clip, audio or overlay; null with nothing selected.
  final String? selectedId;

  /// The selected video clip or audio, if any.
  final Clip? clip;
  final model.Overlay? overlay;

  /// With an audio selected, the overlays that belong to it (its lyrics,
  /// its captions: see `OverlayContent.linkedAudioId`).
  final List<model.Overlay> linkedOverlays;

  /// Whether [linkedOverlays] already lie over their audio.
  final bool linkedInSync;
}

/// A button of the editor toolbar. The toolbar shows, for the current
/// selection, the tools whose [placements] list it, sorted by that value.
class EditorTool {
  const EditorTool({
    required this.id,
    required this.icon,
    required this.label,
    required this.placements,
    required this.onPressed,
    this.iconFor,
    this.labelFor,
    this.enabled,
    this.visible,
    this.sideShortcutLabel,
  });

  final String id;
  final IconData icon;
  final String label;

  /// Where the tool goes: the selections it applies to, each with its order.
  final Map<EditorContext, int> placements;

  /// Overrides [icon] when it depends on the selection.
  final IconData Function(EditorToolContext context)? iconFor;

  /// Overrides [label] when it depends on the selection.
  final String Function(EditorToolContext context)? labelFor;

  /// Defaults to [EditorToolContext.idle].
  final bool Function(EditorToolContext context)? enabled;

  /// Hides the tool for selections it does not fit; defaults to shown.
  final bool Function(EditorToolContext context)? visible;
  final void Function(
    BuildContext context,
    WidgetRef ref,
    EditorToolContext tool,
  )
  onPressed;

  /// When set, the tool is also a shortcut of the side panel (shown in the
  /// order of its idle placement) with this label.
  final String? sideShortcutLabel;

  bool appliesTo(EditorToolContext context) =>
      placements.containsKey(context.kind) && (visible?.call(context) ?? true);
}

/// A button at the start of the player's transport bar.
class TransportAction {
  const TransportAction({
    required this.id,
    required this.order,
    required this.builder,
  });

  final String id;
  final int order;
  final Widget Function(BuildContext context, WidgetRef ref) builder;
}

/// A widget in the title area of the editor's app bar. It may return null
/// (e.g. when [wide] is false and it has nothing to show).
class EditorAppBarAction {
  const EditorAppBarAction({
    required this.id,
    required this.order,
    required this.builder,
  });

  final String id;
  final int order;
  final Widget? Function(BuildContext context, WidgetRef ref, bool wide)
  builder;
}

/// A widget in the home screen's app bar.
class HomeAction {
  const HomeAction({
    required this.id,
    required this.order,
    required this.builder,
  });

  final String id;
  final int order;
  final Widget Function(BuildContext context, WidgetRef ref) builder;
}

/// Asks before exporting which resolutions to produce and how to encode them
/// (starting from [initial]). [estimateBitrates] gives the bitrate in bps of
/// the low, recommended and high levels for a resolution and frame rate (null
/// when unknown). Returns the choice, or null when the user cancels. Without one, the export is a single original-size video.
class ExportStep {
  const ExportStep({required this.id, required this.choose});

  final String id;
  final Future<ExportChoice?> Function(
    BuildContext context,
    Future<int?> nativeShortSide,
    ExportOptions initial,
    Future<List<int>?> Function(ExportResolution resolution, int frameRate)
    estimateBitrates,
  )
  choose;
}

/// Which kind of content a timeline row holds. The core draws the content
/// (it knows the project data); the feature decides whether the row exists.
enum TimelineRowKind { audio, text, image }

/// A row of the timeline, below the video strip: its placeholder, the "+"
/// button at its end and the tap on it when empty. Without the row, the
/// timeline neither shows nor lays out that kind of content.
class TimelineRow {
  const TimelineRow({
    required this.id,
    required this.order,
    required this.kind,
    required this.icon,
    required this.addLabel,
    required this.onAdd,
  });

  final String id;
  final int order;
  final TimelineRowKind kind;
  final IconData icon;

  /// Shown in the empty row, e.g. "Agregar audio".
  final String addLabel;
  final void Function(BuildContext context, WidgetRef ref) onAdd;
}

/// A layer drawn over the preview (and the fullscreen one). Layers sharing an
/// [id] are drawn once, so features that need the same layer can all declare
/// it.
class PreviewLayer {
  const PreviewLayer({
    required this.id,
    required this.order,
    required this.builder,
    this.onTap,
  });

  final String id;
  final int order;

  /// Draws the layer on a canvas of [canvas] pixels; it must ignore touches.
  final Widget Function(BuildContext context, WidgetRef ref, Size canvas)
  builder;

  /// A tap on the editor preview at [point] of a canvas of [canvas] pixels;
  /// returns whether the layer handled it.
  final bool Function(
    BuildContext context,
    WidgetRef ref,
    Offset point,
    Size canvas,
  )?
  onTap;
}

/// A button the timeline draws where two video clips meet, on the strip.
/// It stands for something that belongs to the junction (a transition), so
/// the core only places it and the feature decides what it does.
class JunctionAction {
  const JunctionAction({
    required this.id,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.activeIcon,
    this.isActive,
  });

  final String id;
  final IconData icon;

  /// Shown instead of [icon] when [isActive] says the junction has something
  /// set.
  final IconData? activeIcon;
  final String label;

  /// Whether the junction after clip [outgoing] already has something set.
  final bool Function(VisualClip outgoing)? isActive;

  /// [outgoing] is the clip before the junction, [incoming] the one after.
  final void Function(
    BuildContext context,
    WidgetRef ref,
    VisualClip outgoing,
    VisualClip incoming,
  )
  onPressed;
}

/// An extra way to bring audio into the audio panel, next to importing files
/// and taking the sound of a video. It does everything itself (the core only
/// lists it and calls [onSelected]), e.g. recording and adding the clip.
class AudioSourceOption {
  const AudioSourceOption({
    required this.id,
    required this.order,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onSelected,
  });

  final String id;
  final int order;
  final IconData icon;
  final String title;
  final String subtitle;
  final Future<void> Function(BuildContext context, WidgetRef ref) onSelected;
}

/// What adds a text at a time of the timeline: the editor's own "add a text"
/// flow (asking for it and placing it). Features that offer a text next to
/// their own content (e.g. over an audio) call it through the registry, so
/// they never import the feature that provides it.
class TextCreator {
  const TextCreator({required this.id, required this.add});

  final String id;

  /// Asks for a text and adds it at [startUs] (the playhead when null).
  final Future<void> Function(
    BuildContext context,
    WidgetRef ref, {
    TimelineUs? startUs,
  })
  add;
}

/// Adds automatic captions of what is said in an audio already on the
/// timeline (asking what it needs, such as the language).
class CaptionCreator {
  const CaptionCreator({required this.id, required this.add});

  final String id;
  final Future<void> Function(
    BuildContext context,
    WidgetRef ref,
    AudioClip audio,
  )
  add;
}

/// An optional piece of the app. It plugs into the core only through its
/// contributions, so leaving it out of the list in main.dart removes it
/// completely.
class KlipoFeature {
  const KlipoFeature({
    required this.id,
    this.editorTools = const [],
    this.transportActions = const [],
    this.editorAppBarActions = const [],
    this.homeActions = const [],
    this.exportSteps = const [],
    this.timelineRows = const [],
    this.previewLayers = const [],
    this.junctionActions = const [],
    this.mediaPickers = const [],
    this.audioSources = const [],
    this.textCreators = const [],
    this.captionCreators = const [],
    this.overlayKinds = const [],
    this.init,
  });

  /// Stable name, also used to disable it (KLIPO_DISABLED_FEATURES).
  final String id;
  final List<EditorTool> editorTools;
  final List<TransportAction> transportActions;
  final List<EditorAppBarAction> editorAppBarActions;
  final List<HomeAction> homeActions;
  final List<ExportStep> exportSteps;
  final List<TimelineRow> timelineRows;
  final List<PreviewLayer> previewLayers;
  final List<JunctionAction> junctionActions;
  final List<MediaPickerOverride> mediaPickers;
  final List<AudioSourceOption> audioSources;
  final List<TextCreator> textCreators;
  final List<CaptionCreator> captionCreators;

  /// Kinds of overlay content this feature adds.
  final List<OverlayKind> overlayKinds;

  /// Runs once at startup, before the first frame (e.g. restore a setting).
  final Future<void> Function(ProviderContainer container)? init;
}
