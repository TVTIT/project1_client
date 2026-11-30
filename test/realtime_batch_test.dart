import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/realtime_telemetry/data/realtime_batch.dart';

Map<String, Object> batch() => {
  'protocol_version': 1,
  'message_type': 'telemetry',
  'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
  'gateway_id': 'gw',
  'sensor_id': 's1',
  'message_id': '00000000-0000-4000-8000-000000000001',
  'boot_id': '00000000-0000-4000-8000-000000000002',
  'first_sequence': '9007199254740993',
  'sample_count': 2,
  'measured_at': '2026-11-30T00:00:00.123456Z',
  'sample_interval_us': 10000,
  'samples': [1.0, 2.0],
};

void main() {
  test('retains sequence precision and checks scope', () {
    final event = RealtimeBatch.parse(batch(), 'urn:ngsi-ld:Sensor:gw:s1');
    expect(event.firstSequence, BigInt.parse('9007199254740993'));
    expect(event.samples, [1.0, 2.0]);
    expect(
      () => RealtimeBatch.parse(batch(), 'urn:ngsi-ld:Sensor:gw:other'),
      throwsFormatException,
    );
  });
  test('rejects mismatched sample counts and invalid values', () {
    for (final changes in [
      {'sample_count': 3},
      {'sample_interval_us': 0},
      {'first_sequence': 3},
      {
        'samples': [double.infinity, 2],
      },
    ]) {
      expect(
        () => RealtimeBatch.parse({
          ...batch(),
          ...changes,
        }, 'urn:ngsi-ld:Sensor:gw:s1'),
        throwsFormatException,
      );
    }
  });
}
