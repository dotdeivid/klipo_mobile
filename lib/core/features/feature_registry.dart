import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../media_picker/media_selector.dart';
import 'klipo_feature.dart';
import 'overlay_kind.dart';

/// The enabled features and their contributions, in registration order.
class FeatureRegistry {
  const FeatureRegistry(this.features);

  static const empty = FeatureRegistry([]);

  final List<KlipoFeature> features;

  Iterable<T> _all<T>(List<T> Function(KlipoFeature f) pick) =>
      features.expand(pick);

  /// Tools that apply to [context], sorted by their order in it.
  List<EditorTool> toolsFor(EditorToolContext context) {
    final tools = _all((f) => f.editorTools).where((t) => t.appliesTo(context));
    return _sorted(tools, (t) => t.placements[context.kind]!);
  }

  /// Tools that are side-panel shortcuts, in idle order.
  List<EditorTool> get sideShortcuts => _sorted(
    _all((f) => f.editorTools).where(
      (t) =>
          t.sideShortcutLabel != null &&
          t.placements.containsKey(EditorContext.idle),
    ),
    (t) => t.placements[EditorContext.idle]!,
  );

  List<TransportAction> get transportActions =>
      _sorted(_all((f) => f.transportActions), (a) => a.order);

  List<EditorAppBarAction> get editorAppBarActions =>
      _sorted(_all((f) => f.editorAppBarActions), (a) => a.order);

  List<HomeAction> get homeActions =>
      _sorted(_all((f) => f.homeActions), (a) => a.order);

  List<TimelineRow> get timelineRows =>
      _sorted(_all((f) => f.timelineRows), (a) => a.order);

  /// Extra sources of the audio panel, in order.
  List<AudioSourceOption> get audioSources =>
      _sorted(_all((f) => f.audioSources), (a) => a.order);

  /// The button of the junctions between video clips, if a feature provides
  /// one (the first registered wins).
  JunctionAction? get junctionAction =>
      _all((f) => f.junctionActions).firstOrNull;

  /// The replacement of the system media picker, if a feature provides one
  /// (the first registered wins).
  MediaPickerOverride? get mediaPickerOverride =>
      _all((f) => f.mediaPickers).firstOrNull;

  /// Layers over the preview; one per id, the first registered wins.
  List<PreviewLayer> get previewLayers {
    final seen = <String>{};
    return _sorted(
      _all((f) => f.previewLayers).where((l) => seen.add(l.id)),
      (a) => a.order,
    );
  }

  /// The overlay kinds features add, to save, draw and export them.
  OverlayKinds get overlayKinds =>
      OverlayKinds(_all((f) => f.overlayKinds).toList());

  /// The tool with [id], if a feature provides it.
  EditorTool? toolById(String id) =>
      _all((f) => f.editorTools).where((t) => t.id == id).firstOrNull;

  /// The export step that asks for resolutions, if a feature provides one.
  ExportStep? get exportStep => _all((f) => f.exportSteps).firstOrNull;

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
