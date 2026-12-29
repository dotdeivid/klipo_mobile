// Optional feature module: choose several export resolutions, the frame rate and the quality. Without it the export is a single original-size video.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../export/domain/export_options.dart';
import '../../export/domain/export_resolution.dart';

final exportResolutionsFeature = KlipoFeature(
  id: 'export_resolutions',
  exportSteps: [
    ExportStep(
      id: 'export_resolutions',
      choose: (context, nativeShortSide, initial, estimateBitrates) =>
          showDialog<ExportChoice>(
            context: context,
            builder: (_) => _ResolutionChooser(
              nativeShortSide: nativeShortSide,
              initial: initial,
              estimateBitrates: estimateBitrates,
            ),
          ),
    ),
  ],
);

class _ResolutionChooser extends StatefulWidget {
  const _ResolutionChooser({
    required this.nativeShortSide,
    required this.initial,
    required this.estimateBitrates,
  });

  final Future<int?> nativeShortSide;
  final ExportOptions initial;
  final Future<List<int>?> Function(ExportResolution, int) estimateBitrates;

  @override
  State<_ResolutionChooser> createState() => _ResolutionChooserState();
}

class _ResolutionChooserState extends State<_ResolutionChooser> {
  final _selected = {ExportResolution.original};
  late var _frameRate = widget.initial.frameRate;
  late var _quality = widget.initial.quality;

  int? _native;

  /// Estimated bitrates (bps: low, recommended, high) by resolution and rate.
  final _estimates = <(ExportResolution, int), List<int>>{};
  final _requested = <(ExportResolution, int)>{};

  /// What the estimate chips show: the last resolution and rate asked for.
  (ExportResolution, int)? _shownKey;

  @override
  void initState() {
    super.initState();
    widget.nativeShortSide.then((native) {
      if (!mounted) return;
      setState(() {
        _native = native;
        _refreshEstimate();
      });
    });
  }

  /// Asks for the bitrates of the highest selected resolution at the chosen
  /// rate. With no resolution selected the last ones stay. Call it inside
  /// `setState`.
  void _refreshEstimate() {
    final available = [
      for (final r in ExportResolution.values)
        if (_selected.contains(r) && isResolutionAvailable(r, _native)) r,
    ];
    if (available.isEmpty) return;
    final key = (available.first, _frameRate.fps);
    _shownKey = key;
    if (!_requested.add(key)) return;
    widget.estimateBitrates(key.$1, key.$2).then((bitrates) {
      if (!mounted) return;
      if (bitrates == null || bitrates.length != ExportQuality.values.length) {
        _requested.remove(key);
        return;
      }
      setState(() => _estimates[key] = bitrates);
    });
  }

  /// "≈ 4 Mbps" for [bps], with a decimal under 10 Mbps.
  static String _mbps(int bps) {
    final mbps = bps / 1000000;
    final text = mbps >= 10
        ? mbps.round().toString()
        : mbps.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '≈ $text Mbps';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
    future: widget.nativeShortSide,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final native = snapshot.data;
      final chosen = [
        for (final r in ExportResolution.values)
          if (_selected.contains(r) && isResolutionAvailable(r, native)) r,
      ];
      final bitrates = _estimates[_shownKey];
      // A level that comes out the same as the original (at the bitrate cap
      // or floor) would only repeat it.
      final levels = [
        for (final q in ExportQuality.values)
          if (bitrates == null ||
              q == ExportQuality.recommended ||
              bitrates[q.index] != bitrates[ExportQuality.recommended.index])
            q,
      ];
      final quality = levels.contains(_quality)
          ? _quality
          : ExportQuality.recommended;
      return AlertDialog(
        scrollable: true,
        title: const Text('Exportar'),
        // Wide enough for each row of chips on one line.
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Resolución', style: Theme.of(context).textTheme.labelLarge),
              for (final resolution in ExportResolution.values)
                _option(resolution, native, loading),
              const SizedBox(height: 8),
              _choices<ExportFrameRate>(
                'Fotogramas',
                ExportFrameRate.values,
                _frameRate,
                _frameRateLabel,
                (r) {
                  _frameRate = r;
                  _refreshEstimate();
                },
              ),
              _choices<ExportQuality>('Bitrate', levels, quality, (q) {
                return bitrates == null
                    ? _qualityLabel(q)
                    : _mbps(bitrates[q.index]) +
                          (q == ExportQuality.recommended ? ' · original' : '');
              }, (q) => _quality = q),
              if (chosen.length > 1) ...[
                const SizedBox(height: 8),
                const Text('Se exportan una después de la otra.'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: loading || chosen.isEmpty
                ? null
                : () => Navigator.of(context).pop(
                    ExportChoice(
                      chosen,
                      ExportOptions(frameRate: _frameRate, quality: quality),
                    ),
                  ),
            child: const Text('Exportar'),
          ),
        ],
      );
    },
  );

  /// A titled row of single-choice chips.
  Widget _choices<T>(
    String title,
    List<T> values,
    T selected,
    String Function(T) label,
    void Function(T) pick,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final value in values)
              ChoiceChip(
                label: Text(label(value)),
                selected: value == selected,
                onSelected: (_) => setState(() => pick(value)),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _option(ExportResolution resolution, int? native, bool loading) {
    final available = !loading && isResolutionAvailable(resolution, native);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: available && _selected.contains(resolution),
      onChanged: available
          ? (on) => setState(() {
              on == true
                  ? _selected.add(resolution)
                  : _selected.remove(resolution);
              _refreshEstimate();
            })
          : null,
      title: Text(resolution.label),
    );
  }
}

String _frameRateLabel(ExportFrameRate rate) => switch (rate) {
  ExportFrameRate.fps30 => '30 fps',
  ExportFrameRate.fps60 => '60 fps · original',
};

String _qualityLabel(ExportQuality quality) => switch (quality) {
  ExportQuality.low => 'Baja',
  ExportQuality.recommended => 'Original',
  ExportQuality.high => 'Alta',
};
