import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/date_time_format.dart';
import '../../../l10n/app_localizations.dart';
import '../data/sensor_command_repository.dart';
import '../providers/digital_twin_providers.dart';
import '../providers/sensor_command_provider.dart';
import '../providers/sensor_command_tracker.dart';
import '../providers/sensor_control_provider.dart';
import '../providers/twin_list_provider.dart';

String _commandStatusLabel(L l, String status, DateTime? acknowledgedAt) =>
    switch (status) {
      'pending' => l.commandPending,
      'published' => l.commandPublished,
      'acknowledged' =>
        acknowledgedAt == null ? l.commandUnknown : l.commandAcknowledged,
      'succeeded' => l.commandSucceeded,
      'failed' => l.commandFailed,
      'timeout' => l.commandTimeout,
      'cancelled' => l.commandCancelled,
      _ => l.commandUnknown,
    };

Future<void> showCommandDetailDialog(
  BuildContext context, {
  required String entityId,
  required String commandId,
  bool canWrite = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CommandDetailDialog(
      entityId: entityId,
      commandId: commandId,
      canWrite: canWrite,
    ),
  );
}

class SensorCommandPanel extends ConsumerStatefulWidget {
  const SensorCommandPanel({
    super.key,
    required this.entityId,
    this.canWrite = false,
  });

  final String entityId;
  final bool canWrite;

  @override
  ConsumerState<SensorCommandPanel> createState() => _SensorCommandPanelState();
}

class _SensorCommandPanelState extends ConsumerState<SensorCommandPanel> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(twinSessionScopeProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(sensorCommandListProvider(widget.entityId).notifier).load();
        }
      });
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = ref.watch(sensorCommandListProvider(widget.entityId));
    final notifier = ref.read(
      sensorCommandListProvider(widget.entityId).notifier,
    );
    return KiteCard(
      title: l.commandHistory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.loading) const LinearProgressIndicator(),
          if (state.error != null) ...[
            Text(l.commandLoadError),
            if (state.items.isNotEmpty) Text(l.twinStale),
            if (state.error case ApiException(:final requestId?))
              Text('Request ID: $requestId'),
            TextButton(onPressed: notifier.load, child: Text(l.actionRetry)),
          ],
          if (!state.loading && state.error == null && state.items.isEmpty)
            Text(l.commandEmpty),
          for (final command in state.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
              child: Wrap(
                spacing: KiteSpace.md,
                runSpacing: KiteSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SelectableText(command.commandId),
                  Text(
                    _commandStatusLabel(
                      l,
                      command.status,
                      command.acknowledgedAt,
                    ),
                  ),
                  if (command.sampleIntervalMicros != null)
                    Text(
                      '${(1000000 / command.sampleIntervalMicros!.toDouble()).toStringAsPrecision(6)} Hz',
                    ),
                  Text(formatLocalDateTime(command.issuedAt)),
                  TextButton(
                    onPressed: () => showCommandDetailDialog(
                      context,
                      entityId: widget.entityId,
                      commandId: command.commandId,
                      canWrite: widget.canWrite,
                    ),
                    child: Text(l.commandViewDetail),
                  ),
                ],
              ),
            ),
          if (state.nextCursor != null && !state.loading)
            TextButton(
              onPressed: notifier.loadMore,
              child: Text(l.commandLoadMore),
            ),
          if (state.atCapacity) Text(l.commandCapacity),
        ],
      ),
    );
  }
}

class _CommandDetailDialog extends ConsumerStatefulWidget {
  const _CommandDetailDialog({
    required this.entityId,
    required this.commandId,
    required this.canWrite,
  });
  final String entityId;
  final String commandId;
  final bool canWrite;

  @override
  ConsumerState<_CommandDetailDialog> createState() =>
      _CommandDetailDialogState();
}

class _CommandDetailDialogState extends ConsumerState<_CommandDetailDialog>
    with WidgetsBindingObserver {
  CommandTrackingKey get _key =>
      (entityId: widget.entityId, commandId: widget.commandId);
  late final SensorCommandTracker _tracker;

  @override
  void initState() {
    super.initState();
    _tracker = ref.read(sensorCommandTrackerProvider(_key).notifier);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tracker.resume();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tracker.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(sensorCommandTrackerProvider(_key).notifier).resume();
    } else {
      ref.read(sensorCommandTrackerProvider(_key).notifier).pause();
    }
  }

  bool _canCancel(SensorCommand command) {
    if (AppConfig.currentOrNull?.commandCancelEnabled != true) return false;
    if (!widget.canWrite) return false;
    if (command.status != 'pending') return false;
    if (command.attemptCount != 0) return false;
    return command.expiresAt.isAfter(DateTime.now().toUtc());
  }

  Future<void> _confirmAndCancel() async {
    final l = L.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.commandCancelConfirmTitle),
        content: Text(l.commandCancelConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.commandClose),
          ),
          KiteButton.destructive(
            key: const ValueKey('confirm-cancel-command-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l.commandCancelConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await ref
        .read(sensorCommandCancelProvider(_key).notifier)
        .cancelCommand();
    if (!mounted) return;
    if (ok) {
      await _tracker.refresh();
      if (!mounted) return;
      await ref
          .read(sensorCommandListProvider(widget.entityId).notifier)
          .load();
      if (!mounted) return;
      await ref
          .read(twinStateViewProvider(widget.entityId).notifier)
          .loadState();
    } else {
      final err = ref.read(sensorCommandCancelProvider(_key)).error;
      if (err is ApiException && (err.isUnauthorized || err.isNotFound)) {
        await _tracker.refresh();
      } else if (err is ApiException && err.isForbidden) {
        ref.invalidate(twinMemberGatewaysProvider);
      } else {
        await _tracker.refresh();
      }
    }
  }

  String _originLabel(L l, String origin) => switch (origin) {
    'client' => l.commandOriginClient,
    'reconciliation' => l.commandOriginReconciliation,
    _ => origin,
  };

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final t = KiteText.of(context);
    final c = KiteColors.of(context);
    final detail = ref.watch(sensorCommandTrackerProvider(_key));
    final cancelState = ref.watch(sensorCommandCancelProvider(_key));

    ref.listen(sensorCommandTrackerProvider(_key), (_, next) {
      final error = next.error;
      if (error is ApiException &&
          (error.isUnauthorized || error.isForbidden || error.isNotFound)) {
        ref
            .read(sensorCommandListProvider(widget.entityId).notifier)
            .invalidateForDenial(error);
      }
    });

    final command = detail.command;
    final showCancel = command != null && _canCancel(command);

    String? cancelErrorText;
    final cancelErr = cancelState.error;
    if (cancelErr != null) {
      if (cancelErr is ApiException &&
          cancelErr.code == 'command_not_cancellable') {
        cancelErrorText = l.commandNotCancellable;
      } else if (cancelErr is ApiException && cancelErr.requestId != null) {
        cancelErrorText =
            '${l.commandCancelError} (Request ID: ${cancelErr.requestId})';
      } else {
        cancelErrorText = l.commandCancelError;
      }
    }

    return AlertDialog(
      title: Text(l.commandDetail),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (detail.loading) const LinearProgressIndicator(),
              if (detail.error != null) Text(l.commandLoadError),
              if (command != null) ...[
                SelectableText(command.commandId),
                const SizedBox(height: KiteSpace.xs),
                Text(
                  _commandStatusLabel(
                    l,
                    command.status,
                    command.acknowledgedAt,
                  ),
                  style: t.large,
                ),
                const SizedBox(height: KiteSpace.sm),
                if (command.sampleIntervalMicros != null)
                  Text(
                    '${(1000000 / command.sampleIntervalMicros!.toDouble()).toStringAsPrecision(6)} Hz (${command.sampleIntervalMicros} µs)',
                  ),
                Text(
                  '${l.commandExpires}: ${formatLocalDateTime(command.expiresAt)}',
                ),
                if (command.desiredVersion != null)
                  Text('${l.twinVersion}: ${command.desiredVersion}'),
                Text(
                  '${l.commandAttempts}: ${command.attemptCount ?? l.commandUnknownHistory}',
                ),
                if (command.acknowledgedAt != null)
                  Text(
                    '${l.commandAcknowledgedAt}: ${formatLocalDateTime(command.acknowledgedAt!)}',
                  ),
                if (command.cancelledAt != null)
                  Text(
                    '${l.commandCancelledAt}: ${formatLocalDateTime(command.cancelledAt!)}',
                  ),
                if (command.origin != null)
                  Text(
                    '${l.commandOrigin}: ${_originLabel(l, command.origin!)}',
                  ),
                if (command.rootCommandId != null)
                  SelectableText(
                    '${l.commandRootId}: ${command.rootCommandId}',
                  ),
                if (command.parentCommandId != null)
                  SelectableText(
                    '${l.commandParentId}: ${command.parentCommandId}',
                  ),
                if (command.retryStopReason != null)
                  Text('${l.commandStopReason}: ${command.retryStopReason}'),
                if (command.currentReconciliation != null) ...[
                  const SizedBox(height: KiteSpace.sm),
                  Text(
                    '${l.commandCurrentReconciliation}: ${command.currentReconciliation!.decision}'
                    '${command.currentReconciliation!.reconciledAt != null ? ' (${formatLocalDateTime(command.currentReconciliation!.reconciledAt!)})' : ''}',
                    style: t.small,
                  ),
                ],
              ],
              if (cancelState.cancelled) ...[
                const SizedBox(height: KiteSpace.sm),
                Text(
                  l.commandCancelSuccess,
                  style: t.small.copyWith(color: c.primary),
                ),
              ],
              if (cancelErrorText != null) ...[
                const SizedBox(height: KiteSpace.sm),
                Text(
                  cancelErrorText,
                  style: t.small.copyWith(color: c.destructive),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (showCancel)
          KiteButton.destructive(
            key: const ValueKey('cancel-command-btn'),
            onPressed: cancelState.cancelling ? null : _confirmAndCancel,
            child: Text(
              cancelState.cancelling
                  ? l.commandCancelling
                  : l.commandCancelButton,
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commandClose),
        ),
      ],
    );
  }
}
