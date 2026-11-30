import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';

import 'session_test.dart';

const sensor = 'urn:ngsi-ld:Sensor:gw:s1';
const id = '00000000-0000-4000-8000-000000000001';

Map<String, Object?> command({String entity = sensor}) => {
  'command_id': id,
  'entity_id': entity,
  'status': 'pending',
  'issued_at': '2026-11-30T10:00:00Z',
  'expires_at': '2026-11-30T10:05:00Z',
  'desired_version': '9007199254740993',
  'attempt_count': null,
  'parameters': {'sample_interval_us': 1000000},
};

void main() {
  late FakeAuthRepository auth;
  late HttpSensorCommandRepository repository;
  late Map<String, Object?> body;
  String? link;
  final requests = <http.Request>[];

  setUp(() async {
    auth = FakeAuthRepository();
    await auth.signInWithPassword(email: 'member@example.com', password: 'pwd');
    body = {
      'commands': [command()],
    };
    link = null;
    requests.clear();
    repository = HttpSensorCommandRepository(
      ApiClient(
        authRepository: auth,
        baseUrl: 'https://api.example/v1/',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(body),
            200,
            headers: {if (link != null) 'link': link!},
          );
        }),
      ),
    );
  });
  tearDown(() => auth.dispose());

  test(
    'reads commands with exact identity and unknown attempt count',
    () async {
      final page = await repository.list(sensor);
      expect(page.commands.single.commandId, id);
      expect(page.commands.single.desiredVersion, '9007199254740993');
      expect(page.commands.single.attemptCount, isNull);
      expect(page.commands.single.sampleIntervalMicros, BigInt.from(1000000));
      expect(
        requests.single.url.path,
        '/v1/digital-twins/${Uri.encodeComponent(sensor)}/commands',
      );
      expect(requests.single.url.queryParameters, {'limit': '20'});
    },
  );

  test('rejects other sensor and unsafe pagination link', () async {
    body = {
      'commands': [command(entity: 'urn:ngsi-ld:Sensor:gw:other')],
    };
    await expectLater(repository.list(sensor), throwsFormatException);
    body = {
      'commands': [command()],
    };
    link = '<https://evil.example/v1/digital-twins/x/commands?cursor=x>; rel="next"';
    await expectLater(repository.list(sensor), throwsA(isA<Exception>()));
  });

  test('reads command detail and rejects gateway target', () async {
    body = command();
    final result = await repository.get(sensor, id);
    expect(result.commandId, id);
    await expectLater(
      repository.list('urn:ngsi-ld:Gateway:gw'),
      throwsFormatException,
    );
  });

  test('accepts next link scoped to same sensor', () async {
    link =
        '</v1/digital-twins/$sensor/commands?limit=20&cursor=next>; rel="next"';
    final page = await repository.list(sensor);
    expect(page.nextCursor, 'next');
  });

  test(
    'keeps acknowledged receipt evidence separate from legacy status',
    () async {
      body = {...command(), 'status': 'acknowledged', 'acknowledged_at': null};
      final legacy = await repository.get(sensor, id);
      expect(legacy.acknowledgedAt, isNull);
      body = {
        ...command(),
        'status': 'acknowledged',
        'acknowledged_at': '2026-11-30T10:00:01Z',
      };
      final acknowledged = await repository.get(sensor, id);
      expect(acknowledged.acknowledgedAt, DateTime.utc(2026, 11, 30, 10, 0, 1));
    },
  );
}
