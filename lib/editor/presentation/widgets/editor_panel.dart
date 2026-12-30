import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/ui/feature_registry.dart';
import '../../../core/features/ui/klipo_feature.dart';
import '../../application/editor_controller.dart';

/// The state of the side layout's panel navigator: its [navigatorKey] (it
/// has a state only while that layout is on screen) and whether a tool panel
/// is [open]. One per editor session, held by [editorPanelProvider].
class EditorPanelController {
  final navigatorKey = GlobalKey<NavigatorState>(debugLabel: 'editorPanel');

  /// Whether a tool panel is open in the side layout.
  final open = ValueNotifier<bool>(false);

  bool _disposed = false;

  /// The content of the open panel route, swapped in place when another
  /// panel opens over it; null while no panel route is up.
  _PanelContent? _content;

  /// Which tool and selection the next panel comes from (see [pressTool]).
  Object? _nextId;

  /// Late notifications, after [dispose], no longer touch [open].
  void setOpen(bool value) {
    if (!_disposed) open.value = value;
  }

  void dispose() {
    _disposed = true;
    open.dispose();
  }
}

/// The side panel's controller: alive while the side layout is on screen, so
/// a fresh layout starts with no panel open.
final editorPanelProvider = Provider.autoDispose<EditorPanelController>((ref) {
  final controller = EditorPanelController();
  ref.onDispose(controller.dispose);
  return controller;
});

class _PanelObserver extends NavigatorObserver {
  _PanelObserver(this._panel);

  final EditorPanelController _panel;
  bool _disposed = false;

  /// After this, late notifications no longer touch the controller (which a
  /// remounted layout may already be using).
  void dispose() => _disposed = true;

  void _sync() {
    final open = navigator?.canPop() ?? false;
    // Notifying mid-transition would rebuild during a frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) _panel.setOpen(open);
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _sync();
}

/// Opens a tool panel and returns what it pops with, like
/// [showModalBottomSheet]. In the side layout it opens in the space above the
/// timeline; a panel already open gets the new content in place, with no
/// closing and reopening animation (the old one returns null). Otherwise it
/// opens as a bottom sheet.
///
/// [id] names what the panel shows (by default, the tool and selection
/// [pressTool] opened it from): opening the panel already open does nothing
/// and returns null, so it keeps its state.
Future<T?> showEditorPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  Object? id,
}) {
  final panel = ProviderScope.containerOf(context).read(editorPanelProvider);
  final panelId = id ?? panel._nextId;
  panel._nextId = null;
  final navigator = panel.navigatorKey.currentState;
  if (navigator == null) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: isScrollControlled,
      builder: builder,
    );
  }
  final open = panel._content;
  if (open != null && navigator.canPop()) {
    if (panelId != null && panelId == open.id) return Future.value();
    return open.swap<T>(builder, panelId);
  }
  navigator.popUntil((route) => route.isFirst);
  final content = _PanelContent(builder);
  panel._content = content;
  final result = content.swap<T>(builder, panelId);
  navigator
      .push<Object?>(
        PageRouteBuilder<Object?>(
          transitionDuration: const Duration(milliseconds: 150),
          reverseTransitionDuration: const Duration(milliseconds: 100),
          pageBuilder: (context, _, _) => _PanelFrame(content: content),
          transitionsBuilder: (context, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      )
      .then((value) {
        if (identical(panel._content, content)) panel._content = null;
        content.finish(value);
      });
  return result;
}

/// What the open panel route shows: the builder of the latest panel, with a
/// fresh key so it starts with its own state, and the completer its caller
/// waits on.
class _PanelContent extends ChangeNotifier {
  _PanelContent(this._builder);

  WidgetBuilder _builder;
  int _generation = 0;

  /// What the current panel shows, when known.
  Object? id;
  void Function(Object?)? _complete;

  WidgetBuilder get builder => _builder;
  Key get key => ValueKey(_generation);

  /// Shows [builder] (showing [id]) instead of the current panel, whose
  /// caller gets null.
  Future<T?> swap<T>(WidgetBuilder builder, Object? id) {
    this.id = id;
    _complete?.call(null);
    final completer = Completer<T?>();
    _complete = (value) => completer.complete(value is T ? value : null);
    _builder = builder;
    _generation++;
    notifyListeners();
    return completer.future;
  }

  /// The route closed with [value]: the current panel's result.
  void finish(Object? value) {
    _complete?.call(value);
    _complete = null;
  }
}

/// Runs [tool] for [selection], so a panel it opens at once knows where it
/// comes from: pressing the same tool again on the same selection keeps that
/// panel as it is (see [showEditorPanel]).
void pressTool(
  BuildContext context,
  WidgetRef ref,
  EditorTool tool,
  EditorToolContext selection,
) {
  final panel = ref.read(editorPanelProvider);
  panel._nextId = (tool.id, ref.read(editorProvider).selectedClipId);
  try {
    tool.onPressed(context, ref, selection);
  } finally {
    // A tool that opens no panel, or one later, leaves no stale name.
    panel._nextId = null;
  }
}

/// Space above the timeline in the side layout: the shortcuts, or the open
/// tool panel on top of them.
class EditorSidePanel extends ConsumerStatefulWidget {
  const EditorSidePanel({super.key});

  @override
  ConsumerState<EditorSidePanel> createState() => _EditorSidePanelState();
}

class _EditorSidePanelState extends ConsumerState<EditorSidePanel> {
  late final EditorPanelController _panel;
  late final _observer = _PanelObserver(_panel);

  @override
  void initState() {
    super.initState();
    _panel = ref.read(editorPanelProvider);
    // A fresh navigator has no panel open, whatever the last one left.
    _panel.setOpen(false);
  }

  @override
  void dispose() {
    // Unmounting (rotation, leaving) never pops the panel: reset by hand so
    // Back is not left blocked for the next one.
    _observer.dispose();
    _panel.setOpen(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the controller for as long as this layout is on screen.
    final panel = ref.watch(editorPanelProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: panel.open,
      builder: (context, open, _) => PopScope(
        // Back closes the open panel before leaving the editor.
        canPop: !open,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) panel.navigatorKey.currentState?.maybePop();
        },
        child: Navigator(
          key: panel.navigatorKey,
          observers: [_observer],
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => const _Shortcuts(),
          ),
        ),
      ),
    );
  }
}

class _PanelFrame extends StatelessWidget {
  const _PanelFrame({required this.content});

  final _PanelContent content;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Cerrar',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: content,
              builder: (context, _) => SingleChildScrollView(
                key: content.key,
                child: Builder(builder: content.builder),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shortcuts act on the project as a whole, whatever the toolbar state.
const _idleContext = EditorToolContext(
  kind: EditorContext.idle,
  idle: true,
  canDelete: false,
);

class _Shortcuts extends ConsumerWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(featureRegistryProvider).sideShortcuts;
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 3.6,
        children: [
          for (final tool in tiles)
            Material(
              color: scheme.surfaceContainerLow,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => pressTool(context, ref, tool, _idleContext),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(tool.icon, size: 22, color: scheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tool.sideShortcutLabel!,
                          style: Theme.of(context).textTheme.bodyMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
