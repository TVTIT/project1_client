import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../l10n/app_localizations.dart';
import '../data/sampling_frequency.dart';
import '../data/sampling_snapshot.dart';
import '../data/sensor_control_repository.dart';
import '../providers/digital_twin_providers.dart';
import '../providers/sensor_command_provider.dart';
import '../providers/sensor_control_provider.dart';
import '../providers/twin_list_provider.dart';

Future<SamplingReceipt?> showSamplingChangeDialog(
  BuildContext context, {
  required String entityId,
  required SamplingSnapshot snapshot,
}) {
  return showDialog<SamplingReceipt?>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        SamplingChangeDialog(entityId: entityId, snapshot: snapshot),
  );
}

class SamplingChangeDialog extends ConsumerStatefulWidget {
  const SamplingChangeDialog({
    super.key,
    required this.entityId,
    required this.snapshot,
  });

  final String entityId;
  final SamplingSnapshot snapshot;

  @override
  ConsumerState<SamplingChangeDialog> createState() =>
      _SamplingChangeDialogState();
}

class _SamplingChangeDialogState extends ConsumerState<SamplingChangeDialog> {
  final _controller = TextEditingController();
  SamplingFrequency? _parsed;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final current = widget.snapshot.desiredIntervalMicros;
    if (current != null) {
      final hz = 1000000 / current.toDouble();
      _controller.text = hz.toStringAsPrecision(6);
      _validateInput(_controller.text, allowComma: false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _validateInput(String raw, {required bool allowComma}) {
    if (raw.trim().isEmpty) {
      setState(() {
        _parsed = null;
        _validationError = null;
      });
      return;
    }
    try {
      final freq = SamplingFrequency.parseUserInput(
        raw,
        allowCommaDecimal: allowComma,
      );
      setState(() {
        _parsed = freq;
        _validationError = null;
      });
    } on FormatException {
      setState(() {
        _parsed = null;
        _validationError = L.of(context).samplingInputInvalid;
      });
    }
  }

  String _formatError(L l, Object error) {
    if (error is ApiException) {
      return switch (error.code) {
        'desired_version_conflict' => l.samplingVersionConflict,
        'command_in_progress' => l.samplingCommandInProgress,
        'idempotency_conflict' => l.samplingIdempotencyConflict,
        'desired_version_overflow' => l.samplingVersionOverflow,
        _ when error.requestId != null =>
          '${l.samplingSubmitError} (Request ID: ${error.requestId})',
        _ => l.samplingSubmitError,
      };
    }
    return l.samplingSubmitError;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final t = KiteText.of(context);
    final c = KiteColors.of(context);
    final allowComma = Localizations.localeOf(context).languageCode == 'vi';
    final controlState = ref.watch(sensorControlProvider(widget.entityId));
    final version =
        ref
            .watch(twinStateViewProvider(widget.entityId))
            .state
            ?.samplingSnapshot
            ?.desiredVersion ??
        widget.snapshot.desiredVersion;

    ref.listen(sensorControlProvider(widget.entityId), (previous, next) {
      if (next.receipt != null && previous?.receipt != next.receipt) {
        ref.read(twinStateViewProvider(widget.entityId).notifier).loadState();
        ref.read(sensorCommandListProvider(widget.entityId).notifier).load();
        if (mounted) {
          Navigator.of(context).pop(next.receipt);
        }
        return;
      }
      if (next.uncertain && previous?.uncertain != true) {
        if (mounted) {
          Navigator.of(context).pop(null);
        }
        return;
      }
      final err = next.error;
      if (err != null && previous?.error != err && err is ApiException) {
        if (err.code == 'desired_version_conflict') {
          ref.read(twinStateViewProvider(widget.entityId).notifier).loadState();
        } else if (err.code == 'command_in_progress') {
          ref.read(sensorCommandListProvider(widget.entityId).notifier).load();
        } else if (err.isForbidden) {
          ref.invalidate(twinMemberGatewaysProvider);
        } else if (err.isNotFound || err.isUnauthorized) {
          ref
              .read(twinStateViewProvider(widget.entityId).notifier)
              .invalidateForDenial(err);
          ref
              .read(sensorCommandListProvider(widget.entityId).notifier)
              .invalidateForDenial(err);
        }
      }
    });

    final currentInterval = widget.snapshot.desiredIntervalMicros;
    final currentHz = currentInterval != null
        ? '${(1000000 / currentInterval.toDouble()).toStringAsPrecision(6)} Hz ($currentInterval µs)'
        : l.samplingUnavailable;

    final effectivePreview = _parsed != null
        ? '${(1000000 / _parsed!.intervalMicros.toDouble()).toStringAsPrecision(6)} Hz (${_parsed!.intervalMicros} µs)'
        : '—';

    final canSubmit =
        !controlState.submitting &&
        !controlState.uncertain &&
        _parsed != null &&
        version != null;

    return AlertDialog(
      title: Text(l.samplingChangeTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.samplingTargetSensor, style: t.small),
              const SizedBox(height: KiteSpace.xs),
              SelectableText(
                widget.entityId,
                style: t.muted.copyWith(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: KiteSpace.md),
              Text(l.samplingCurrentDesired, style: t.small),
              const SizedBox(height: KiteSpace.xs),
              Text(currentHz, style: t.p),
              const SizedBox(height: KiteSpace.md),
              Text(l.samplingInputLabel, style: t.small),
              const SizedBox(height: KiteSpace.xs),
              TextField(
                key: const ValueKey('sampling-frequency-input'),
                controller: _controller,
                enabled: !controlState.submitting,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  hintText: l.samplingInputHint,
                  errorText: _validationError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) =>
                    _validateInput(value, allowComma: allowComma),
              ),
              const SizedBox(height: KiteSpace.md),
              Text(
                '${l.samplingEffectivePreview}: $effectivePreview',
                style: t.small.copyWith(color: c.mutedForeground),
              ),
              const SizedBox(height: KiteSpace.md),
              Container(
                padding: const EdgeInsets.all(KiteSpace.sm),
                decoration: BoxDecoration(
                  color: c.muted.withValues(alpha: 0.4),
                  borderRadius: KiteRadius.allSm,
                ),
                child: Text(l.samplingEffectNotice, style: t.small),
              ),
              if (controlState.error != null) ...[
                const SizedBox(height: KiteSpace.md),
                Text(
                  _formatError(l, controlState.error!),
                  style: t.small.copyWith(color: c.destructive),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: controlState.submitting
              ? null
              : () {
                  ref
                      .read(sensorControlProvider(widget.entityId).notifier)
                      .clearOutcome();
                  Navigator.of(context).pop(null);
                },
          child: Text(l.commandClose),
        ),
        KiteButton(
          key: const ValueKey('sampling-confirm-submit-btn'),
          onPressed: canSubmit
              ? () {
                  ref
                      .read(sensorControlProvider(widget.entityId).notifier)
                      .submit(_parsed!, version);
                }
              : null,
          child: Text(
            controlState.submitting
                ? l.samplingSubmitting
                : l.samplingConfirmSubmit,
          ),
        ),
      ],
    );
  }
}
