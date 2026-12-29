import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import 'digital_twin_dto.dart';
import 'sampling_frequency.dart';

class SamplingReceipt {
  const SamplingReceipt({
    required this.status,
    required this.desiredVersion,
    this.commandId,
    this.expiresAt,
  });
  final String status;
  final String desiredVersion;
  final String? commandId;
  final DateTime? expiresAt;
}

abstract interface class SensorControlRepository {
  Future<SamplingReceipt> updateSampling(
    String entityId,
    SamplingFrequency frequency, {
    required String expectedVersion,
    required String idempotencyKey,
  });
  Future<void> cancel(String entityId, String commandId);
}

class HttpSensorControlRepository implements SensorControlRepository {
  const HttpSensorControlRepository(this._client);
  final ApiClient _client;

  @override
  Future<void> cancel(String entityId, String commandId) async {
    final entity = EntityUrn.parse(entityId);
    if (entity.type != EntityType.sensor ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        ).hasMatch(commandId) ||
        commandId == '00000000-0000-0000-0000-000000000000') {
      throw const FormatException('Invalid command ID');
    }
    final response = await _client.post(
      'digital-twins/${entity.encoded}/commands/$commandId/cancel',
    );
    if (response.statusCode != 200 ||
        response.data['entity_id'] != entityId ||
        response.data['command_id'] != commandId ||
        response.data['status'] != 'cancelled') {
      throw const FormatException('Invalid cancellation response');
    }
  }

  @override
  Future<SamplingReceipt> updateSampling(
    String entityId,
    SamplingFrequency frequency, {
    required String expectedVersion,
    required String idempotencyKey,
  }) async {
    final entity = EntityUrn.parse(entityId);
    if (entity.type != EntityType.sensor ||
        !RegExp(r'^[0-9]{1,19}$').hasMatch(expectedVersion) ||
        BigInt.parse(expectedVersion) > BigInt.parse('9223372036854775807') ||
        !RegExp(r'^[\x21-\x7e]{1,128}$').hasMatch(idempotencyKey)) {
      throw const FormatException('Invalid sampling intent');
    }
    final body =
        '{"frequency_hz":${frequency.jsonNumber},"expected_desired_version":${jsonEncode(expectedVersion)}}';
    final response = await _client.patchEncodedJson(
      'digital-twins/${entity.encoded}/desired-state',
      jsonBody: body,
      idempotencyKey: idempotencyKey,
    );
    final status = response.data['status'];
    final version = response.data['desired_version'];
    final commandId = response.data['command_id'];
    final expiryRaw = response.data['expires_at'];
    final expiresAt = expiryRaw is String
        ? DateTime.tryParse(expiryRaw)?.toUtc()
        : null;
    final validId =
        commandId is String &&
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        ).hasMatch(commandId) &&
        commandId != '00000000-0000-0000-0000-000000000000';
    if (response.data['entity_id'] != entityId ||
        version is! String ||
        !RegExp(r'^[0-9]{1,19}$').hasMatch(version) ||
        BigInt.parse(version) > BigInt.parse('9223372036854775807') ||
        !((response.statusCode == 202 &&
                status == 'pending' &&
                validId &&
                expiresAt != null) ||
            (response.statusCode == 200 &&
                status == 'unchanged' &&
                commandId == null))) {
      throw const FormatException('Invalid sampling receipt');
    }
    return SamplingReceipt(
      status: status as String,
      desiredVersion: version,
      commandId: commandId as String?,
      expiresAt: expiresAt,
    );
  }
}

final sensorControlRepositoryProvider = Provider<SensorControlRepository>(
  (ref) => HttpSensorControlRepository(ref.watch(apiClientProvider)),
);
