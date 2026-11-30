import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session.dart';
import '../../../core/network/api_exception.dart';
import '../data/sensor_command_repository.dart';
import 'digital_twin_providers.dart';

class SensorCommandListState {
  const SensorCommandListState({
    this.items = const [],
    this.nextCursor,
    this.loading = false,
    this.error,
    this.atCapacity = false,
    this.loaded = false,
  });
  final List<SensorCommand> items;
  final String? nextCursor;
  final bool loading;
  final Object? error;
  final bool atCapacity;
  final bool loaded;
}

class SensorCommandListNotifier extends Notifier<SensorCommandListState> {
  SensorCommandListNotifier(this.entityId);
  final String entityId;
  int _sequence = 0;
  int _pages = 0;
  final _cursors = <String>{};

  @override
  SensorCommandListState build() {
    ref.watch(twinSessionScopeProvider);
    _sequence++;
    _pages = 0;
    _cursors.clear();
    return const SensorCommandListState();
  }

  Future<void> load() async {
    _sequence++;
    _pages = 0;
    _cursors.clear();
    await _fetch();
  }

  Future<void> loadMore() async {
    if (state.loading || state.nextCursor == null || state.atCapacity) return;
    await _fetch(cursor: state.nextCursor);
  }

  void invalidateForDenial(ApiException error) {
    if (!error.isUnauthorized && !error.isForbidden && !error.isNotFound) {
      return;
    }
    _sequence++;
    _pages = 0;
    _cursors.clear();
    state = SensorCommandListState(error: error);
  }

  Future<void> _fetch({String? cursor}) async {
    if (!ref.read(sessionProvider).isAuthenticated) return;
    final before = state;
    final seq = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final userId = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        seq == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        userId == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;
    state = SensorCommandListState(
      items: before.items,
      nextCursor: cursor,
      loading: true,
      loaded: before.loaded,
    );
    try {
      final page = await ref
          .read(sensorCommandRepositoryProvider)
          .list(entityId, cursor: cursor);
      if (!current()) return;
      final priorItems = cursor == null ? <SensorCommand>[] : before.items;
      final existing = priorItems.map((c) => c.commandId).toSet();
      if (page.commands.any((c) => !existing.add(c.commandId))) {
        throw const FormatException('Duplicate commands across pages');
      }
      if (cursor != null) _cursors.add(cursor);
      if (page.nextCursor != null &&
          (_cursors.contains(page.nextCursor) || page.commands.isEmpty)) {
        throw const FormatException('Command pagination made no progress');
      }
      _pages++;
      final atCapacity = _pages >= 20 && page.nextCursor != null;
      state = SensorCommandListState(
        items: List.unmodifiable([...priorItems, ...page.commands]),
        nextCursor: atCapacity ? null : page.nextCursor,
        atCapacity: atCapacity,
        loaded: true,
      );
    } catch (error) {
      if (!current()) return;
      final denied =
          error is ApiException &&
          (error.isUnauthorized || error.isForbidden || error.isNotFound);
      state = SensorCommandListState(
        items: denied ? const [] : before.items,
        nextCursor: denied ? null : cursor,
        error: error,
        loaded: !denied && before.loaded,
      );
    }
  }
}

final sensorCommandListProvider = NotifierProvider.autoDispose
    .family<SensorCommandListNotifier, SensorCommandListState, String>(
      SensorCommandListNotifier.new,
    );
