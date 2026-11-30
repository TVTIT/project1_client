import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/sampling_snapshot.dart';

void main() {
  test('distinguishes desired from confirmed and preserves exact version', () {
    final snapshot = SamplingSnapshot.fromJson({
      'desired_version': '9007199254740993',
      'last_desired_at': '2026-11-30T09:59:00Z',
      'desired_state': {'sample_interval_us': 1000000},
      'reported_state': {
        'sample_interval_us': 10,
        'configuration': {
          'sample_interval_us': 2000000,
          'desired_version': '12',
          'applied_at': '2026-11-30T10:00:00Z',
        },
      },
    });
    expect(snapshot.desiredVersion, '9007199254740993');
    expect(snapshot.desiredAt, DateTime.utc(2026, 11, 30, 9, 59));
    expect(snapshot.desiredIntervalMicros, BigInt.from(1000000));
    expect(snapshot.confirmedIntervalMicros, BigInt.from(2000000));
    expect(snapshot.confirmedVersion, '12');
  });

  test('never treats observation or coerced version as confirmed', () {
    for (final value in [null, 0, '-1', '9223372036854775808']) {
      final snapshot = SamplingSnapshot.fromJson({
        'desired_version': value,
        'reported_state': {'sample_interval_us': 1000000},
      });
      expect(snapshot.desiredVersion, isNull);
      expect(snapshot.confirmedIntervalMicros, isNull);
    }
  });

  test('state response retains raw version provenance for write safety', () {
    final state = TwinStateResponse.fromJson({
      'id': 'urn:ngsi-ld:Sensor:gw:s1',
      'type': 'Sensor',
      'gateway_id': 'gw',
      'desired_version': 42,
      'reported_state': <String, Object?>{},
      'desired_state': <String, Object?>{},
    });
    expect(state.desiredVersion, '42');
    expect(state.samplingSnapshot?.desiredVersion, isNull);
  });
}
