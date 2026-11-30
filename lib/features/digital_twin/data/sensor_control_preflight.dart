import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gateways/data/gateway_dto.dart';
import '../../gateways/data/gateway_repository.dart';
import 'digital_twin_dto.dart';
import 'digital_twin_repository.dart';
import 'sensor_command_repository.dart';

/// Advisory preflight; server authorization and concurrency checks remain final.
abstract interface class ControlPreflight {
  Future<bool> canSubmit(String entityId, String expectedVersion);
  Future<bool> canRetry(String entityId);
}

class SensorControlPreflight implements ControlPreflight {
  const SensorControlPreflight(this._gateways, this._twins, this._commands);
  final GatewayRepository _gateways;
  final DigitalTwinRepository _twins;
  final SensorCommandRepository _commands;

  @override
  Future<bool> canRetry(String entityId) async {
    final entity = EntityUrn.parse(entityId);
    if (entity.type != EntityType.sensor) return false;
    final memberships = await _gateways.getGateways();
    final matches = memberships.where((g) => g.gatewayId == entity.gatewayId);
    if (matches.length != 1 ||
        (matches.single.role != GatewayRole.owner &&
            matches.single.role != GatewayRole.operator)) {
      return false;
    }
    final state = await _twins.getTwinState(entityId);
    if (state.id != entityId ||
        state.type != 'Sensor' ||
        state.gatewayId != entity.gatewayId) {
      return false;
    }
    await _commands.list(entityId);
    return true;
  }

  @override
  Future<bool> canSubmit(String entityId, String expectedVersion) async {
    final entity = EntityUrn.parse(entityId);
    if (entity.type != EntityType.sensor) return false;
    final memberships = await _gateways.getGateways();
    final matches = memberships.where((g) => g.gatewayId == entity.gatewayId);
    if (matches.length != 1 ||
        (matches.single.role != GatewayRole.owner &&
            matches.single.role != GatewayRole.operator)) {
      return false;
    }
    final state = await _twins.getTwinState(entityId);
    if (state.id != entityId ||
        state.type != 'Sensor' ||
        state.gatewayId != entity.gatewayId ||
        state.samplingSnapshot?.desiredVersion != expectedVersion) {
      return false;
    }
    String? cursor;
    final seen = <String>{};
    for (var page = 0; page < 20; page++) {
      final result = await _commands.list(entityId, cursor: cursor);
      for (final command in result.commands) {
        if (command.entityId != entityId ||
            !{
              'succeeded',
              'failed',
              'timeout',
              'cancelled',
            }.contains(command.status)) {
          return false;
        }
      }
      cursor = result.nextCursor;
      if (cursor == null) return true;
      if (!seen.add(cursor)) return false;
    }
    return false;
  }
}

final sensorControlPreflightProvider = Provider<ControlPreflight>(
  (ref) => SensorControlPreflight(
    ref.watch(gatewayRepositoryProvider),
    ref.watch(digitalTwinRepositoryProvider),
    ref.watch(sensorCommandRepositoryProvider),
  ),
);
