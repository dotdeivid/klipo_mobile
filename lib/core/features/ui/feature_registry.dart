import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../media_picker/media_selector.dart';
import '../contracts/feature_contracts.dart';
import 'klipo_feature.dart';
import 'overlay_kind.dart';

/// The enabled features and their contributions, in registration order. The
/// registry is constant while the app runs, so everything is sorted once.
class FeatureRegistry {
  FeatureRegistry(this.features);

  static final empty = FeatureRegistry(const []);

  final List<KlipoFeature> features;

  List<T> _all<T>(List<T> Function(KlipoFeature f) pick) => [
    for (final feature in features) ...pick(feature),
  ];

  late final List<EditorTool> _tools = _all((f) => f.editorTools);

  /// Every tool sorted, per selection, by its order there (ties keep the
  /// registration order); `visible` is checked per call.
  late final Map<EditorContext, List<EditorTool>> _toolsByContext = {
    for (final context in EditorContext.values)
      context: _sorted(
        _tools.where((t) => t.placements.containsKey(context)),
        (t) => t.placements[context]!,
      ),
  };

  /// Tools that apply to [context], sorted by their order in it.
  List<EditorTool> toolsFor(EditorToolContext context) => [
    for (final tool in _toolsByContext[context.kind]!)
      if (tool.appliesTo(context)) tool,
  ];

  /// Tools that are side-panel shortcuts, in idle order.
  late final List<EditorTool> sideShortcuts = [
    for (final tool in _toolsByContext[EditorContext.idle]!)
      if (tool.sideShortcutLabel != null) tool,
  ];

  late final List<TransportAction> transportActions = _sorted(
    _all((f) => f.transportActions),
    (a) => a.order,
  );

  late final List<EditorAppBarAction> editorAppBarActions = _sorted(
    _all((f) => f.editorAppBarActions),
    (a) => a.order,
  );

  late final List<HomeAction> homeActions = _sorted(
    _all((f) => f.homeActions),
    (a) => a.order,
  );

  /// Rows of the timeline; one per id, the first registered wins (features
  /// whose content shares a row each declare it, so it exists with any).
  late final List<TimelineRow> timelineRows = () {
    final seen = <String>{};
    return _sorted(
      _all((f) => f.timelineRows).where((r) => seen.add(r.id)),
      (a) => a.order,
    );
  }();

  /// Extra sources of the audio panel, in order.
  late final List<AudioSourceOption> audioSources = _sorted(
    _all((f) => f.audioSources),
    (a) => a.order,
  );

  /// The button of the junctions between video clips, if a feature provides
  /// one (the first registered wins).
  late final JunctionAction? junctionAction = _all((f) => f.junctionActions)
      .firstOrNull;

  /// The replacement of the system media picker, if a feature provides one
  /// (the first registered wins).
  late final MediaPickerOverride? mediaPickerOverride = _all(
    (f) => f.mediaPickers,
  ).firstOrNull;

  /// What adds a text at a time of the timeline, if a feature provides it
  /// (the first registered wins).
  late final TextCreator? textCreator = _all((f) => f.textCreators).firstOrNull;

  /// What adds captions of an audio, if a feature provides it (the first
  /// registered wins).
  late final CaptionCreator? captionCreator = _all((f) => f.captionCreators)
      .firstOrNull;

  /// Layers over the preview; one per id, the first registered wins.
  late final List<PreviewLayer> previewLayers = () {
    final seen = <String>{};
    return _sorted(
      _all((f) => f.previewLayers).where((l) => seen.add(l.id)),
      (a) => a.order,
    );
  }();

  /// The overlay kinds features add, to save, draw and export them.
  late final OverlayKinds overlayKinds = OverlayKinds(
    _all((f) => f.overlayKinds),
  );

  late final Map<String, EditorTool> _toolsById = {
    for (final tool in _tools.reversed) tool.id: tool,
  };

  /// The tool with [id], if a feature provides it.
  EditorTool? toolById(String id) => _toolsById[id];

  /// The export step that asks for resolutions, if a feature provides one.
  late final ExportStep? exportStep = _all((f) => f.exportSteps).firstOrNull;

  /// What `main.dart` overrides so the layers that must not know the UI
  /// (projects, export) read what the features contribute through contracts.
  List<Override> get overrides => [
    featureRegistryProvider.overrideWithValue(this),
    overlayCodecsProvider.overrideWithValue(overlayKinds.codecs),
    featureOverlayExportersProvider.overrideWith(
      (ref) => overlayKinds.exporters(ref),
    ),
  ];

  static List<T> _sorted<T>(Iterable<T> items, int Function(T) order) {
    final list = items.toList();
    // List.sort is not stable: tie-break on registration order.
    final index = {for (var i = 0; i < list.length; i++) list[i]: i};
    list.sort((a, b) {
      final byOrder = order(a).compareTo(order(b));
      return byOrder != 0 ? byOrder : index[a]!.compareTo(index[b]!);
    });
    return list;
  }
}

/// The registry of the running app; main.dart overrides it with the enabled
/// features. Empty by default, so core code works with none.
final featureRegistryProvider = Provider<FeatureRegistry>(
  (ref) => FeatureRegistry.empty,
);
