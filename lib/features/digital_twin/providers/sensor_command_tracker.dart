import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session.dart';
import '../../../core/network/api_exception.dart';
import '../data/sensor_command_repository.dart';
import 'digital_twin_providers.dart';

typedef CommandTrackingKey = ({String entityId, String commandId});

class CommandTrackingState {
  const CommandTrackingState({
    this.command,
    this.loading = false,
    this.tracking = false,
    this.error,
  });
  final SensorCommand? command;
  final bool loading;
  final bool tracking;
  final Object? error;
}

/// Polls only one command, with no overlapping reads and a bounded deadline.
class SensorCommandTracker extends Notifier<CommandTrackingState> {
  SensorCommandTracker(this.key);
  final CommandTrackingKey key;
  Timer? _timer;
  int _sequence = 0;
  int _failures = 0;
  bool _paused = false;
  bool _finalRead = false;
  bool _stopped = false;

  @override
  CommandTrackingState build() {
    ref.watch(twinSessionScopeProvider);
    _sequence++;
    _timer?.cancel();
    _failures = 0;
    _finalRead = false;
    _paused = false;
    _stopped = false;
    ref.onDispose(() => _timer?.cancel());
    return const CommandTrackingState();
  }

  void pause() {
    _paused = true;
    _timer?.cancel();
    state = CommandTrackingState(
      command: state.command,
      loading: state.loading,
      error: state.error,
    );
  }

  /// Used while a widget is being disposed; does not notify listeners.
  void stop() {
    _paused = true;
    _stopped = true;
    _sequence++;
    _timer?.cancel();
  }

  Future<void> resume() async {
    _paused = false;
    if (_stopped) {
      _stopped = false;
      state = CommandTrackingState(command: state.command, error: state.error);
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (state.loading ||
        _paused ||
        !ref.read(sessionProvider).isAuthenticated) {
      return;
    }
    _timer?.cancel();
    final previous = state.command;
    final sequence = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final userId = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        sequence == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        userId == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = CommandTrackingState(command: previous, loading: true);
    try {
      final command = await ref
          .read(sensorCommandRepositoryProvider)
          .get(key.entityId, key.commandId);
      if (!current()) return;
      _failures = 0;
      final active = {
        'pending',
        'published',
        'acknowledged',
      }.contains(command.status);
      final expired = !command.expiresAt.isAfter(DateTime.now().toUtc());
      final schedule = active && !_paused && (!expired || !_finalRead);
      if (expired) _finalRead = true;
      state = CommandTrackingState(command: command, tracking: schedule);
      if (schedule) {
        _schedule(expired ? Duration.zero : const Duration(seconds: 2));
      }
    } catch (error) {
      if (!current()) return;
      final denied =
          error is ApiException &&
          (error.isUnauthorized || error.isForbidden || error.isNotFound);
      final retry =
          !denied &&
          !_paused &&
          previous != null &&
          {'pending', 'published', 'acknowledged'}.contains(previous.status) &&
          previous.expiresAt.isAfter(DateTime.now().toUtc());
      _failures++;
      state = CommandTrackingState(
        command: denied ? null : previous,
        error: error,
        tracking: retry,
      );
      if (retry) {
        _schedule(Duration(seconds: _failures < 5 ? _failures * 2 : 10));
      }
    }
  }

  void _schedule(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, () {
      if (ref.mounted) unawaited(refresh());
    });
  }
}

final sensorCommandTrackerProvider = NotifierProvider.autoDispose
    .family<SensorCommandTracker, CommandTrackingState, CommandTrackingKey>(
      SensorCommandTracker.new,
    );
