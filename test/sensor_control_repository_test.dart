import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/digital_twin/data/sampling_frequency.dart';
import 'package:kite/features/digital_twin/data/sensor_control_repository.dart';

import 'session_test.dart';

void main() {
  test('sends exact decimal and version without mutation retry', () async {
    final auth = FakeAuthRepository();
    await auth.signInWithPassword(email: 'member@example.com', password: 'pwd');
    addTearDown(auth.dispose);
    final requests = <http.Request>[];
    final client = ApiClient(
      authRepository: auth,
      baseUrl: 'https://api.example/v1/',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
            'status': 'unchanged',
            'command_id': null,
            'desired_version': '9007199254740993',
          }),
          200,
        );
      }),
    );
    final repo = HttpSensorControlRepository(client);
    final receipt = await repo.updateSampling(
      'urn:ngsi-ld:Sensor:gw:s1',
      SamplingFrequency.parse('0.10000000001'),
      expectedVersion: '9007199254740993',
      idempotencyKey: 'test-key',
    );
    expect(receipt.status, 'unchanged');
    expect(requests.single.method, 'PATCH');
    expect(requests.single.headers['Idempotency-Key'], 'test-key');
    expect(
      requests.single.body,
      '{"frequency_hz":0.10000000001,"expected_desired_version":"9007199254740993"}',
    );
  });

  test('cancel posts empty body without idempotency key', () async {
    final auth = FakeAuthRepository();
    await auth.signInWithPassword(email: 'member@example.com', password: 'pwd');
    addTearDown(auth.dispose);
    late http.Request observed;
    const commandId = '00000000-0000-4000-8000-000000000001';
    final repo = HttpSensorControlRepository(
      ApiClient(
        authRepository: auth,
        baseUrl: 'https://api.example/v1/',
        httpClient: MockClient((request) async {
          observed = request;
          return http.Response(
            jsonEncode({
              'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
              'command_id': commandId,
              'status': 'cancelled',
              'desired_version': '1',
              'cancelled_at': '2026-11-30T12:00:00Z',
            }),
            200,
          );
        }),
      ),
    );
    await repo.cancel('urn:ngsi-ld:Sensor:gw:s1', commandId);
    expect(observed.method, 'POST');
    expect(observed.body, isEmpty);
    expect(observed.headers.containsKey('Idempotency-Key'), isFalse);
  });

  test('requires command expiry on accepted sampling intent', () async {
    final auth = FakeAuthRepository();
    await auth.signInWithPassword(email: 'member@example.com', password: 'pwd');
    addTearDown(auth.dispose);
    var expiry = '2026-12-01T00:00:00Z';
    final repo = HttpSensorControlRepository(
      ApiClient(
        authRepository: auth,
        baseUrl: 'https://api.example/v1/',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
              'status': 'pending',
              'command_id': '00000000-0000-4000-8000-000000000001',
              'desired_version': '1',
              'expires_at': expiry,
            }),
            202,
          ),
        ),
      ),
    );
    Future<SamplingReceipt> send() => repo.updateSampling(
      'urn:ngsi-ld:Sensor:gw:s1',
      SamplingFrequency.parse('1'),
      expectedVersion: '0',
      idempotencyKey: 'key',
    );
    expect((await send()).expiresAt, DateTime.utc(2026, 12, 1));
    expiry = 'not-a-date';
    await expectLater(send(), throwsFormatException);
  });
}
