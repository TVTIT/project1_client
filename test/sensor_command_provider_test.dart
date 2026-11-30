import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/network/api_exception.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/providers/sensor_command_provider.dart';

import 'session_test.dart';

const entity = 'urn:ngsi-ld:Sensor:gw:s1';

class FakeCommands implements SensorCommandRepository {
  int calls = 0;
  Future<SensorCommandPage> Function()? handler;
  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) {
    calls++;
    return handler?.call() ?? Future.value(const SensorCommandPage([], null));
  }

  @override
  Future<SensorCommand> get(String entityId, String commandId) =>
      throw UnimplementedError();
}

void main() {
  late FakeAuthRepository auth;
  late FakeCommands repo;
  late ProviderContainer container;
  setUp(() {
    auth = FakeAuthRepository();
    repo = FakeCommands();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    auth.dispose();
  });
  void signIn(String id) => container
      .read(sessionProvider.notifier)
      .setSession(
        SessionUser(userId: id, name: 'Member', email: 'a@example.com'),
      );

  test('does not load commands without a session', () async {
    final subscription = container.listen(
      sensorCommandListProvider(entity),
      (_, _) {},
    );
    await container.read(sensorCommandListProvider(entity).notifier).load();
    expect(repo.calls, 0);
    expect(container.read(sensorCommandListProvider(entity)).loaded, isFalse);
    subscription.close();
  });

  test('marks an authorized empty command list as loaded', () async {
    signIn('user-1');
    final sub = container.listen(sensorCommandListProvider(entity), (_, _) {});
    await container.read(sensorCommandListProvider(entity).notifier).load();
    expect(container.read(sensorCommandListProvider(entity)).loaded, isTrue);
    sub.close();
  });

  test('ignores response belonging to previous user', () async {
    signIn('user-1');
    final pending = Completer<SensorCommandPage>();
    repo.handler = () => pending.future;
    final subscription = container.listen(
      sensorCommandListProvider(entity),
      (_, _) {},
    );
    final load = container
        .read(sensorCommandListProvider(entity).notifier)
        .load();
    signIn('user-2');
    pending.complete(const SensorCommandPage([], 'old'));
    await load;
    expect(
      container.read(sensorCommandListProvider(entity)).nextCursor,
      isNull,
    );
    subscription.close();
  });

  test('retains session on 404 and clears scoped items', () async {
    signIn('user-1');
    repo.handler = () => Future.error(
      const ApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'not found',
      ),
    );
    final subscription = container.listen(
      sensorCommandListProvider(entity),
      (_, _) {},
    );
    await container.read(sensorCommandListProvider(entity).notifier).load();
    expect(container.read(sensorCommandListProvider(entity)).items, isEmpty);
    expect(container.read(sessionProvider).isAuthenticated, isTrue);
    subscription.close();
  });

  test(
    'retains stale data on refresh failure but clears it on denial',
    () async {
      signIn('user-1');
      final command = SensorCommand(
        commandId: '00000000-0000-4000-8000-000000000001',
        entityId: entity,
        status: 'pending',
        issuedAt: DateTime.utc(2026),
        expiresAt: DateTime.utc(2027),
      );
      repo.handler = () async => SensorCommandPage([command], null);
      final subscription = container.listen(
        sensorCommandListProvider(entity),
        (_, _) {},
      );
      final notifier = container.read(
        sensorCommandListProvider(entity).notifier,
      );
      await notifier.load();
      repo.handler = () async => throw const ApiException(
        statusCode: 503,
        code: 'service_unavailable',
        message: 'unavailable',
      );
      await notifier.load();
      expect(container.read(sensorCommandListProvider(entity)).items, [
        command,
      ]);
      expect(
        container.read(sensorCommandListProvider(entity)).error,
        isNotNull,
      );
      repo.handler = () async => throw const ApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'not found',
      );
      await notifier.load();
      expect(container.read(sensorCommandListProvider(entity)).items, isEmpty);
      subscription.close();
    },
  );
}
