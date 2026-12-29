import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/data/sensor_control_preflight.dart';
import 'package:kite/features/gateways/data/gateway_dto.dart';

import 'c7_state_regression_test.dart' show StateRepository;
import 'gateway_list_provider_test.dart' show FakeGatewayRepository;

const sensor = 'urn:ngsi-ld:Sensor:gw:s1';

class Commands implements SensorCommandRepository {
  List<SensorCommand> commands = [];
  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) async =>
      SensorCommandPage(commands, null);
  @override
  Future<SensorCommand> get(String entityId, String commandId) =>
      throw UnimplementedError();
}

void main() {
  test('rechecks membership, current version and active commands', () async {
    final gateways = FakeGatewayRepository()
      ..items = [
        const GatewayItem(
          gatewayId: 'gw',
          name: 'Gateway',
          role: GatewayRole.viewer,
        ),
      ];
    final states = StateRepository()
      ..stateHandler = () async => TwinStateResponse.fromJson({
        'id': sensor,
        'type': 'Sensor',
        'gateway_id': 'gw',
        'desired_version': '7',
        'reported_state': <String, dynamic>{},
        'desired_state': <String, dynamic>{},
      });
    final commands = Commands();
    final preflight = SensorControlPreflight(gateways, states, commands);
    expect(await preflight.canSubmit(sensor, '7'), isFalse);
    gateways.items = [
      const GatewayItem(
        gatewayId: 'gw',
        name: 'Gateway',
        role: GatewayRole.operator,
      ),
    ];
    expect(await preflight.canSubmit(sensor, '6'), isFalse);
    expect(await preflight.canSubmit(sensor, '7'), isTrue);
    commands.commands = [
      SensorCommand(
        commandId: '00000000-0000-4000-8000-000000000001',
        entityId: sensor,
        status: 'pending',
        issuedAt: DateTime.utc(2026),
        expiresAt: DateTime.utc(2027),
      ),
    ];
    expect(await preflight.canSubmit(sensor, '7'), isFalse);
  });
}
