import '../export/domain/export_events.dart';
import 'generated/engine_api.g.dart';

/// What the export changed, as the native side reports it. Codes this app
/// does not know are left out.
List<ExportWarning> exportWarningsOf(List<ExportWarningMessage> messages) => [
  for (final warning in messages)
    if (warning.code == 'resolution_reduced')
      ResolutionReduced(warning.value ?? 0)
    else if (warning.code == 'hdr_to_sdr')
      const HdrToSdr(),
];
