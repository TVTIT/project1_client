import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_time_format.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/realtime_telemetry_provider.dart';

class RealtimeTelemetryPanel extends ConsumerStatefulWidget {
  const RealtimeTelemetryPanel({
    super.key,
    required this.sensorUrn,
    this.unit,
    this.sensorName,
    this.onOpenHistory,
  });

  final String sensorUrn;
  final String? unit;
  final String? sensorName;
  final VoidCallback? onOpenHistory;

  @override
  ConsumerState<RealtimeTelemetryPanel> createState() =>
      _RealtimeTelemetryPanelState();
}

class _RealtimeTelemetryPanelState extends ConsumerState<RealtimeTelemetryPanel>
    with WidgetsBindingObserver {
  late final RealtimeTelemetryNotifier _notifier;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(realtimeTelemetryProvider(widget.sensorUrn).notifier);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifier.start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _notifier.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _notifier.pause();
    }
  }

  (String label, IconData icon, Color color) _statusMeta(
    L l,
    KiteColors c,
    RealtimeStatus status,
  ) => switch (status) {
    RealtimeStatus.disconnected => (
      l.realtimeConnecting,
      Icons.sync,
      c.mutedForeground,
    ),
    RealtimeStatus.connecting => (
      l.realtimeConnecting,
      Icons.sync,
      c.mutedForeground,
    ),
    RealtimeStatus.subscribing => (
      l.realtimeSubscribing,
      Icons.subscriptions_outlined,
      c.mutedForeground,
    ),
    RealtimeStatus.syncing => (
      l.realtimeSyncing,
      Icons.cloud_sync_outlined,
      c.primary,
    ),
    RealtimeStatus.live => (l.realtimeLive, Icons.sensors, c.primary),
    RealtimeStatus.waitingForSamples => (
      l.realtimeWaitingForSamples,
      Icons.hourglass_empty,
      c.mutedForeground,
    ),
    RealtimeStatus.interrupted => (
      l.realtimeInterrupted,
      Icons.wifi_off,
      c.destructive,
    ),
    RealtimeStatus.unavailable => (
      l.realtimeUnavailable,
      Icons.cloud_off,
      c.mutedForeground,
    ),
    RealtimeStatus.unauthorized => (
      l.realtimeUnauthorized,
      Icons.lock_outline,
      c.destructive,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final t = KiteText.of(context);
    final c = KiteColors.of(context);
    final state = ref.watch(realtimeTelemetryProvider(widget.sensorUrn));
    final (statusText, statusIcon, statusColor) = _statusMeta(
      l,
      c,
      state.status,
    );

    Widget metricCard(String label, String value) {
      return Container(
        constraints: const BoxConstraints(minWidth: 180),
        padding: const EdgeInsets.all(KiteSpace.md),
        decoration: BoxDecoration(
          color: c.card,
          border: Border.all(color: c.border),
          borderRadius: KiteRadius.allMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: t.small.copyWith(color: c.mutedForeground)),
            const SizedBox(height: KiteSpace.xs),
            Text(value, style: t.large),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 18, color: statusColor),
                const SizedBox(width: KiteSpace.xs),
                Text(
                  statusText,
                  style: t.small.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: KiteSpace.sm,
              runSpacing: KiteSpace.xs,
              children: [
                if (state.status == RealtimeStatus.interrupted)
                  KiteButton.outline(
                    key: const ValueKey('realtime-reconnect-btn'),
                    onPressed: () => ref
                        .read(
                          realtimeTelemetryProvider(widget.sensorUrn).notifier,
                        )
                        .reconnect(),
                    child: Text(l.realtimeReconnect),
                  ),
                if (widget.onOpenHistory != null)
                  TextButton(
                    key: const ValueKey('realtime-open-history-btn'),
                    onPressed: widget.onOpenHistory,
                    child: Text(l.realtimeOpenHistory),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: KiteSpace.lg),
        if (state.status == RealtimeStatus.unauthorized)
          Container(
            padding: const EdgeInsets.all(KiteSpace.md),
            decoration: BoxDecoration(
              color: c.destructive.withValues(alpha: 0.1),
              border: Border.all(color: c.destructive),
              borderRadius: KiteRadius.allMd,
            ),
            child: Text(l.realtimeUnauthorized),
          )
        else ...[
          Wrap(
            spacing: KiteSpace.md,
            runSpacing: KiteSpace.md,
            children: [
              metricCard(
                l.realtimeLatestValue,
                state.latestValue != null
                    ? state.latestValue!.toStringAsFixed(4)
                    : '—',
              ),
              metricCard(
                l.realtimeObservedAt,
                state.latestObservedAt != null
                    ? formatLocalDateTime(state.latestObservedAt!)
                    : '—',
              ),
              metricCard(
                l.realtimeUnit,
                (widget.unit != null && widget.unit!.isNotEmpty)
                    ? widget.unit!
                    : '—',
              ),
            ],
          ),
          if (state.stale) ...[
            const SizedBox(height: KiteSpace.md),
            Text(
              l.realtimeStaleNotice,
              style: t.small.copyWith(color: c.mutedForeground),
            ),
          ],
          if (state.hasGap) ...[
            const SizedBox(height: KiteSpace.sm),
            Text(
              l.realtimeGapNotice,
              style: t.small.copyWith(color: c.mutedForeground),
            ),
          ],
          const SizedBox(height: KiteSpace.lg),
          KiteCard(
            title: l.twinLive,
            child: KiteTemporalChart(
              series: [
                TemporalChartSeries(
                  name: widget.sensorName ?? widget.sensorUrn,
                  color: c.primary,
                  segments: state.points.isEmpty ? const [] : [state.points],
                ),
              ],
              unit: widget.unit,
              emptyMessage: l.realtimeWaitingForSamples,
            ),
          ),
        ],
      ],
    );
  }
}
