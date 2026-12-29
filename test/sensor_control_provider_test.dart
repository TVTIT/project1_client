import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/network/api_exception.dart';
import 'package:kite/features/digital_twin/data/sampling_frequency.dart';
import 'package:kite/features/digital_twin/data/sensor_control_preflight.dart';
import 'package:kite/features/digital_twin/data/sensor_control_repository.dart';
import 'package:kite/features/digital_twin/providers/sensor_control_provider.dart';

import 'session_test.dart';

class ControlRepo implements SensorControlRepository {
  final calls = <String>[];
  @override
  Future<SamplingReceipt> updateSampling(
    String entityId,
    SamplingFrequency frequency, {
    required String expectedVersion,
    required String idempotencyKey,
  }) async {
    calls.add('${frequency.jsonNumber}/$expectedVersion/$idempotencyKey');
    if (calls.length == 1) throw const NetworkException('timeout');
    return const SamplingReceipt(status: 'unchanged', desiredVersion: '1');
  }

  @override
  Future<void> cancel(String entityId, String commandId) async {}
}

class AllowedPreflight implements ControlPreflight {
  bool allowed = true;
  @override
  Future<bool> canSubmit(String entityId, String expectedVersion) async =>
      allowed;
  @override
  Future<bool> canRetry(String entityId) async => allowed;
}

void main() {
  test('uncertain outcome can only replay the identical intent', () async {
    final auth = FakeAuthRepository();
    final repo = ControlRepo();
    final preflight = AllowedPreflight();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorControlRepositoryProvider.overrideWithValue(repo),
        sensorControlPreflightProvider.overrideWithValue(preflight),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'User', email: 'u@example.com'),
        );
    const entity = 'urn:ngsi-ld:Sensor:gw:s1';
    final notifier = container.read(sensorControlProvider(entity).notifier);
    await notifier.submit(SamplingFrequency.parse('0.1'), '1');
    expect(container.read(sensorControlProvider(entity)).uncertain, isTrue);
    await notifier.submit(SamplingFrequency.parse('2'), '2');
    expect(repo.calls, hasLength(1));
    preflight.allowed = false;
    await notifier.retryUncertain();
    expect(repo.calls, hasLength(1));
    expect(container.read(sensorControlProvider(entity)).uncertain, isTrue);
    preflight.allowed = true;
    await notifier.retryUncertain();
    expect(repo.calls, hasLength(2));
    expect(repo.calls.first, repo.calls.last);
    expect(
      container.read(sensorControlProvider(entity)).receipt?.status,
      'unchanged',
    );
  });

  test('does not send an intent when the fresh preflight denies', () async {
    final auth = FakeAuthRepository();
    final repo = ControlRepo();
    final preflight = AllowedPreflight()..allowed = false;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorControlRepositoryProvider.overrideWithValue(repo),
        sensorControlPreflightProvider.overrideWithValue(preflight),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'User', email: 'u@example.com'),
        );
    const entity = 'urn:ngsi-ld:Sensor:gw:s1';
    await container
        .read(sensorControlProvider(entity).notifier)
        .submit(SamplingFrequency.parse('1'), '1');
    expect(repo.calls, isEmpty);
  });
}
