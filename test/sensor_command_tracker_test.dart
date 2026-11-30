import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/providers/sensor_command_tracker.dart';

import 'session_test.dart';

const entity = 'urn:ngsi-ld:Sensor:gw:s1';
const id = '00000000-0000-4000-8000-000000000001';
const key = (entityId: entity, commandId: id);

class TrackingRepository implements SensorCommandRepository {
  int calls = 0;
  Future<SensorCommand> Function()? handler;
  @override
  Future<SensorCommand> get(String entityId, String commandId) {
    calls++;
    return handler!();
  }

  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) =>
      throw UnimplementedError();
}

SensorCommand fixture(String status) => SensorCommand(
  commandId: id,
  entityId: entity,
  status: status,
  issuedAt: DateTime.utc(2026),
  expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
);

void main() {
  test('stopped tracker discards in-flight result and can resume', () async {
    final auth = FakeAuthRepository();
    final repo = TrackingRepository();
    final pending = Completer<SensorCommand>();
    repo.handler = () => pending.future;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u1',
            name: 'Member',
            email: 'u@example.com',
          ),
        );
    final sub = container.listen(sensorCommandTrackerProvider(key), (_, _) {});
    final tracker = container.read(sensorCommandTrackerProvider(key).notifier);
    final first = tracker.refresh();
    tracker.stop();
    pending.complete(fixture('succeeded'));
    await first;
    expect(container.read(sensorCommandTrackerProvider(key)).command, isNull);
    repo.handler = () async => fixture('failed');
    await tracker.resume();
    expect(
      container.read(sensorCommandTrackerProvider(key)).command?.status,
      'failed',
    );
    sub.close();
  });

  test('only one read at a time and terminal result stops tracking', () async {
    final auth = FakeAuthRepository();
    final repo = TrackingRepository();
    final pending = Completer<SensorCommand>();
    repo.handler = () => pending.future;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u1',
            name: 'Member',
            email: 'u@example.com',
          ),
        );
    final sub = container.listen(sensorCommandTrackerProvider(key), (_, _) {});
    final notifier = container.read(sensorCommandTrackerProvider(key).notifier);
    final first = notifier.refresh();
    await notifier.refresh();
    expect(repo.calls, 1);
    pending.complete(fixture('succeeded'));
    await first;
    expect(
      container.read(sensorCommandTrackerProvider(key)).command?.status,
      'succeeded',
    );
    expect(container.read(sensorCommandTrackerProvider(key)).tracking, isFalse);
    sub.close();
  });

  test('late response cannot cross session change', () async {
    final auth = FakeAuthRepository();
    final repo = TrackingRepository();
    final pending = Completer<SensorCommand>();
    repo.handler = () => pending.future;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u1',
            name: 'Member',
            email: 'u@example.com',
          ),
        );
    final sub = container.listen(sensorCommandTrackerProvider(key), (_, _) {});
    final first = container
        .read(sensorCommandTrackerProvider(key).notifier)
        .refresh();
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u2',
            name: 'Other',
            email: 'v@example.com',
          ),
        );
    pending.complete(fixture('succeeded'));
    await first;
    expect(container.read(sensorCommandTrackerProvider(key)).command, isNull);
    sub.close();
  });
}
