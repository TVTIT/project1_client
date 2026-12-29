import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Signature for building the realtime telemetry panel across feature boundaries
/// without digital_twin directly importing realtime_telemetry presentation internals.
typedef RealtimeTelemetryBuilder = Widget Function(
  BuildContext context, {
  required String sensorUrn,
  String? unit,
  String? sensorName,
  VoidCallback? onOpenHistory,
});

/// Shared provider for building the realtime telemetry panel.
final realtimeTelemetryBuilderProvider = Provider<RealtimeTelemetryBuilder>((
  ref,
) {
  return (context, {required sensorUrn, unit, sensorName, onOpenHistory}) =>
      const SizedBox.shrink();
});
