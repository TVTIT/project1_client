import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_time_format.dart';
import '../../../l10n/app_localizations.dart';
import '../data/sampling_snapshot.dart';

class SamplingSnapshotCard extends StatelessWidget {
  const SamplingSnapshotCard({
    super.key,
    required this.snapshot,
    this.canWrite = false,
    this.hasActiveCommand = false,
    this.uncertain = false,
    this.submitting = false,
    this.uncertainError,
    this.onChangeFrequency,
    this.onRecheckUncertain,
    this.onRetryUncertain,
    this.onDiscardUncertain,
  });

  final SamplingSnapshot snapshot;
  final bool canWrite;
  final bool hasActiveCommand;
  final bool uncertain;
  final bool submitting;
  final String? uncertainError;
  final VoidCallback? onChangeFrequency;
  final VoidCallback? onRecheckUncertain;
  final VoidCallback? onRetryUncertain;
  final VoidCallback? onDiscardUncertain;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final t = KiteText.of(context);
    final c = KiteColors.of(context);

    Widget section(
      String heading,
      BigInt? interval,
      String? version,
      String empty,
      DateTime? at,
    ) {
      final hz = interval == null ? null : 1000000 / interval.toDouble();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(heading, style: t.large),
          const SizedBox(height: KiteSpace.sm),
          if (interval == null)
            Text(empty)
          else ...[
            Text('$interval µs'),
            Text('${hz!.toStringAsPrecision(6)} Hz'),
          ],
          if (version != null) Text('${l.twinVersion}: $version'),
          if (at != null) Text(formatLocalDateTime(at)),
        ],
      );
    }

    final showChangeButton =
        canWrite && snapshot.desiredVersion != null && !uncertain;

    return KiteCard(
      title: l.samplingTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: KiteSpace.xxl,
            runSpacing: KiteSpace.lg,
            children: [
              section(
                l.samplingDesired,
                snapshot.desiredIntervalMicros,
                snapshot.desiredVersion,
                l.samplingUnavailable,
                snapshot.desiredAt,
              ),
              section(
                l.samplingConfirmed,
                snapshot.confirmedIntervalMicros,
                snapshot.confirmedVersion,
                l.samplingUnconfirmed,
                snapshot.confirmedAt,
              ),
            ],
          ),
          if (showChangeButton) ...[
            const SizedBox(height: KiteSpace.lg),
            Wrap(
              spacing: KiteSpace.md,
              runSpacing: KiteSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KiteButton(
                  key: const ValueKey('sampling-change-btn'),
                  onPressed: hasActiveCommand || submitting
                      ? null
                      : onChangeFrequency,
                  child: Text(l.samplingChangeButton),
                ),
                if (hasActiveCommand)
                  Text(
                    l.samplingActiveCommandBlocked,
                    style: t.small.copyWith(color: c.mutedForeground),
                  ),
              ],
            ),
          ],
          if (uncertain) ...[
            const SizedBox(height: KiteSpace.lg),
            Container(
              padding: const EdgeInsets.all(KiteSpace.md),
              decoration: BoxDecoration(
                color: c.muted.withValues(alpha: 0.4),
                border: Border.all(color: c.border),
                borderRadius: KiteRadius.allMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.samplingUncertainTitle,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: KiteSpace.xs),
                  Text(l.samplingUncertainDescription, style: t.small),
                  if (uncertainError != null) ...[
                    const SizedBox(height: KiteSpace.xs),
                    Text(
                      uncertainError!,
                      style: t.small.copyWith(color: c.destructive),
                    ),
                  ],
                  const SizedBox(height: KiteSpace.md),
                  Wrap(
                    spacing: KiteSpace.sm,
                    runSpacing: KiteSpace.sm,
                    children: [
                      KiteButton.outline(
                        key: const ValueKey('sampling-recheck-btn'),
                        onPressed: submitting ? null : onRecheckUncertain,
                        child: Text(l.samplingRecheckState),
                      ),
                      if (canWrite)
                        KiteButton(
                          key: const ValueKey('sampling-retry-exact-btn'),
                          onPressed: submitting ? null : onRetryUncertain,
                          child: Text(
                            submitting
                                ? l.samplingSubmitting
                                : l.samplingRetryExact,
                          ),
                        ),
                      TextButton(
                        onPressed: submitting ? null : onDiscardUncertain,
                        child: Text(l.samplingDiscardUncertain),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
