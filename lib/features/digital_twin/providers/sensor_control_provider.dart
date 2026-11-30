import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/uuid_utils.dart';
import '../data/sampling_frequency.dart';
import '../data/sensor_control_preflight.dart';
import '../data/sensor_control_repository.dart';
import 'digital_twin_providers.dart';

class SensorControlState {
  const SensorControlState({
    this.submitting = false,
    this.uncertain = false,
    this.pendingFrequency,
    this.receipt,
    this.error,
  });
  final bool submitting;
  final bool uncertain;
  final SamplingFrequency? pendingFrequency;
  final SamplingReceipt? receipt;
  final Object? error;
}

class SensorControlNotifier extends Notifier<SensorControlState> {
  SensorControlNotifier(this.entityId);
  final String entityId;
  SamplingFrequency? _frequency;
  String? _version;
  String? _key;
  int _sequence = 0;

  @override
  SensorControlState build() {
    ref.watch(twinSessionScopeProvider);
    _sequence++;
    _frequency = null;
    _version = null;
    _key = null;
    return const SensorControlState();
  }

  void clearOutcome() {
    if (state.submitting || state.uncertain) return;
    state = const SensorControlState();
  }

  void clearUncertain() {
    if (state.submitting) return;
    _sequence++;
    _frequency = null;
    _version = null;
    _key = null;
    state = const SensorControlState();
  }

  Future<void> submit(SamplingFrequency frequency, String version) async {
    if (state.submitting ||
        state.uncertain ||
        !ref.read(sessionProvider).isAuthenticated) {
      return;
    }
    final sequence = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final user = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        sequence == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        user == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = SensorControlState(submitting: true, pendingFrequency: frequency);
    try {
      final allowed = await ref
          .read(sensorControlPreflightProvider)
          .canSubmit(entityId, version);
      if (!current()) return;
      if (!allowed) {
        state = SensorControlState(
          error: StateError('Control preflight denied'),
        );
        return;
      }
    } catch (error) {
      if (current()) state = SensorControlState(error: error);
      return;
    }
    _frequency = frequency;
    _version = version;
    _key = generateUuidV4();
    await _send();
  }

  Future<void> retryUncertain() async {
    if (!state.uncertain ||
        state.submitting ||
        _key == null ||
        !ref.read(sessionProvider).isAuthenticated) {
      return;
    }
    final sequence = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final user = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        sequence == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        user == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = SensorControlState(
      submitting: true,
      uncertain: true,
      pendingFrequency: _frequency,
    );
    try {
      final allowed = await ref
          .read(sensorControlPreflightProvider)
          .canRetry(entityId);
      if (!current()) return;
      if (!allowed) {
        state = SensorControlState(
          uncertain: true,
          pendingFrequency: _frequency,
          error: StateError('Control preflight denied'),
        );
        return;
      }
    } catch (error) {
      if (current()) {
        state = SensorControlState(
          uncertain: true,
          pendingFrequency: _frequency,
          error: error,
        );
      }
      return;
    }
    state = SensorControlState(uncertain: true, pendingFrequency: _frequency);
    await _send();
  }

  Future<void> _send() async {
    final previouslyUncertain = state.uncertain;
    final sequence = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final user = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        sequence == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        user == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = SensorControlState(
      submitting: true,
      uncertain: previouslyUncertain,
      pendingFrequency: _frequency,
    );
    try {
      final receipt = await ref
          .read(sensorControlRepositoryProvider)
          .updateSampling(
            entityId,
            _frequency!,
            expectedVersion: _version!,
            idempotencyKey: _key!,
          );
      if (!current()) return;
      _frequency = null;
      _version = null;
      _key = null;
      state = SensorControlState(receipt: receipt);
    } catch (error) {
      if (!current()) return;
      final isIdempotencyConflict =
          error is ApiException && error.code == 'idempotency_conflict';
      final uncertain =
          !isIdempotencyConflict &&
          (error is NetworkException ||
              error is FormatException ||
              (error is ApiException &&
                  (error.statusCode >= 500 ||
                      (previouslyUncertain && error.isConflict))));
      if (!uncertain) {
        _frequency = null;
        _version = null;
        _key = null;
      }
      state = SensorControlState(
        uncertain: uncertain,
        pendingFrequency: uncertain ? _frequency : null,
        error: error,
      );
    }
  }
}

final sensorControlProvider =
    NotifierProvider.family<SensorControlNotifier, SensorControlState, String>(
      SensorControlNotifier.new,
    );

typedef CommandCancelKey = ({String entityId, String commandId});

class SensorCommandCancelState {
  const SensorCommandCancelState({
    this.cancelling = false,
    this.cancelled = false,
    this.error,
  });
  final bool cancelling;
  final bool cancelled;
  final Object? error;
}

class SensorCommandCancelNotifier extends Notifier<SensorCommandCancelState> {
  SensorCommandCancelNotifier(this.key);
  final CommandCancelKey key;
  int _sequence = 0;

  @override
  SensorCommandCancelState build() {
    ref.watch(twinSessionScopeProvider);
    _sequence++;
    return const SensorCommandCancelState();
  }

  Future<bool> cancelCommand() async {
    if (state.cancelling || !ref.read(sessionProvider).isAuthenticated) {
      return false;
    }
    final sequence = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final userId = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        sequence == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        userId == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = const SensorCommandCancelState(cancelling: true);
    try {
      await ref
          .read(sensorControlRepositoryProvider)
          .cancel(key.entityId, key.commandId);
      if (!current()) return false;
      state = const SensorCommandCancelState(cancelled: true);
      return true;
    } catch (error) {
      if (!current()) return false;
      state = SensorCommandCancelState(error: error);
      return false;
    }
  }
}

final sensorCommandCancelProvider = NotifierProvider.autoDispose
    .family<
      SensorCommandCancelNotifier,
      SensorCommandCancelState,
      CommandCancelKey
    >(SensorCommandCancelNotifier.new);
