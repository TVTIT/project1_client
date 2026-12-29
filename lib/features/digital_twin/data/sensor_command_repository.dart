import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/link_header.dart';
import 'digital_twin_dto.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

bool _validUuid(Object? value) =>
    value is String &&
    _uuid.hasMatch(value) &&
    value != '00000000-0000-0000-0000-000000000000';

class CurrentReconciliation {
  const CurrentReconciliation({required this.decision, this.reconciledAt});
  final String decision;
  final DateTime? reconciledAt;

  static CurrentReconciliation? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final decision = raw['decision'];
    if (decision is! String || decision.isEmpty) return null;
    final atRaw = raw['reconciled_at'];
    if (atRaw != null && atRaw is! String) return null;
    final reconciledAt = atRaw is String
        ? DateTime.tryParse(atRaw)?.toUtc()
        : null;
    if (atRaw != null && reconciledAt == null) return null;
    return CurrentReconciliation(
      decision: decision,
      reconciledAt: reconciledAt,
    );
  }
}

class SensorCommand {
  const SensorCommand({
    required this.commandId,
    required this.entityId,
    required this.status,
    required this.issuedAt,
    required this.expiresAt,
    this.desiredVersion,
    this.attemptCount,
    this.sampleIntervalMicros,
    this.acknowledgedAt,
    this.cancelledAt,
    this.retryStopReason,
    this.origin,
    this.rootCommandId,
    this.parentCommandId,
    this.reconcileBlocked,
    this.rootReconcileBlocked,
    this.rootAutoSuccessorsUsed,
    this.currentReconciliation,
  });

  final String commandId;
  final String entityId;
  final String status;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String? desiredVersion;
  final int? attemptCount;
  final BigInt? sampleIntervalMicros;
  final DateTime? acknowledgedAt;
  final DateTime? cancelledAt;
  final String? retryStopReason;
  final String? origin;
  final String? rootCommandId;
  final String? parentCommandId;
  final bool? reconcileBlocked;
  final bool? rootReconcileBlocked;
  final int? rootAutoSuccessorsUsed;
  final CurrentReconciliation? currentReconciliation;

  factory SensorCommand.parse(Map<String, dynamic> json, String entityId) {
    final id = json['command_id'];
    final status = json['status'];
    final version = json['desired_version'];
    final attempts = json['attempt_count'];
    final issued = json['issued_at'];
    final expires = json['expires_at'];
    final acknowledgement = json['acknowledged_at'];
    final cancelledRaw = json['cancelled_at'];
    final stopReason = json['retry_stop_reason'];
    final origin = json['origin'];
    final rootId = json['root_command_id'];
    final parentId = json['parent_command_id'];
    final reconcileBlocked = json['reconcile_blocked'];
    final rootReconcileBlocked = json['root_reconcile_blocked'];
    final rootSuccessors = json['root_auto_successors_used'];
    final parameters = json['parameters'];
    final intervalRaw = parameters is Map
        ? parameters['sample_interval_us']
        : null;
    final interval = switch (intervalRaw) {
      int n => BigInt.from(n),
      BigInt n => n,
      _ => null,
    };
    if (!_validUuid(id) ||
        json['entity_id'] != entityId ||
        status is! String ||
        status.isEmpty ||
        (version != null &&
            (version is! String || !RegExp(r'^[0-9]+$').hasMatch(version))) ||
        (attempts != null && (attempts is! int || attempts < 0)) ||
        (parameters != null &&
            (parameters is! Map ||
                interval == null ||
                interval < BigInt.from(10000) ||
                interval > (BigInt.one << 53))) ||
        issued is! String ||
        (acknowledgement != null && acknowledgement is! String) ||
        (cancelledRaw != null && cancelledRaw is! String) ||
        (stopReason != null && stopReason is! String) ||
        (origin != null && origin is! String) ||
        (rootId != null && !_validUuid(rootId)) ||
        (parentId != null && !_validUuid(parentId)) ||
        (reconcileBlocked != null && reconcileBlocked is! bool) ||
        (rootReconcileBlocked != null && rootReconcileBlocked is! bool) ||
        (rootSuccessors != null &&
            (rootSuccessors is! int || rootSuccessors < 0)) ||
        expires is! String) {
      throw const FormatException('Invalid command response');
    }
    final issuedAt = DateTime.tryParse(issued);
    final expiresAt = DateTime.tryParse(expires);
    final acknowledgedAt = acknowledgement is String
        ? DateTime.tryParse(acknowledgement)?.toUtc()
        : null;
    final cancelledAt = cancelledRaw is String
        ? DateTime.tryParse(cancelledRaw)?.toUtc()
        : null;
    if (issuedAt == null ||
        expiresAt == null ||
        (acknowledgement != null && acknowledgedAt == null) ||
        (cancelledRaw != null && cancelledAt == null)) {
      throw const FormatException('Invalid command timestamp');
    }
    return SensorCommand(
      commandId: id as String,
      entityId: entityId,
      status: status,
      issuedAt: issuedAt.toUtc(),
      expiresAt: expiresAt.toUtc(),
      desiredVersion: version as String?,
      attemptCount: attempts as int?,
      sampleIntervalMicros: interval,
      acknowledgedAt: acknowledgedAt,
      cancelledAt: cancelledAt,
      retryStopReason: stopReason as String?,
      origin: origin as String?,
      rootCommandId: rootId as String?,
      parentCommandId: parentId as String?,
      reconcileBlocked: reconcileBlocked as bool?,
      rootReconcileBlocked: rootReconcileBlocked as bool?,
      rootAutoSuccessorsUsed: rootSuccessors as int?,
      currentReconciliation: CurrentReconciliation.tryParse(
        json['current_reconciliation'],
      ),
    );
  }
}

class SensorCommandPage {
  const SensorCommandPage(this.commands, this.nextCursor);
  final List<SensorCommand> commands;
  final String? nextCursor;
}

abstract interface class SensorCommandRepository {
  Future<SensorCommandPage> list(String entityId, {String? cursor});
  Future<SensorCommand> get(String entityId, String commandId);
}

class HttpSensorCommandRepository implements SensorCommandRepository {
  const HttpSensorCommandRepository(this._client);
  final ApiClient _client;

  String _path(String entityId) {
    final entity = EntityUrn.parse(entityId);
    if (entity.type != EntityType.sensor) {
      throw const FormatException('Command target must be a Sensor');
    }
    return 'digital-twins/${entity.encoded}/commands';
  }

  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) async {
    if (cursor != null && (cursor.isEmpty || cursor.length > 512)) {
      throw const FormatException('Invalid command cursor');
    }
    final path = _path(entityId);
    final query = {'limit': '20', 'cursor': ?cursor};
    final request = _client.buildUri(path, query);
    final response = await _client.getEnvelope(path, queryParams: query);
    final raw = response.asMap['commands'];
    if (raw is! List || raw.length > 20) {
      throw const FormatException('Invalid command list');
    }
    final commands = raw
        .map((row) {
          if (row is! Map<String, dynamic>) {
            throw const FormatException('Invalid command');
          }
          return SensorCommand.parse(row, entityId);
        })
        .toList(growable: false);
    if (commands.map((c) => c.commandId).toSet().length != commands.length) {
      throw const FormatException('Duplicate command');
    }
    String canonical(String path) {
      final parts = path.split('/');
      if (parts.length != 5 ||
          parts[0] != '' ||
          parts[1] != 'v1' ||
          parts[2] != 'digital-twins' ||
          parts[4] != 'commands') {
        throw const FormatException('Invalid command path');
      }
      return '/v1/digital-twins/${EntityUrn.parse(Uri.decodeComponent(parts[3])).urn}/commands';
    }

    final next = SafeLinkParser.resolveAndValidateNextLink(
      rawLinkHeader: response.link,
      requestUri: request,
      baseUri: request,
      expectedPath: request.path,
      allowedQueryParams: const {'limit', 'cursor'},
      canonicalizePath: canonical,
    );
    final nextCursor = next?.queryParameters['cursor'];
    if (next != null &&
        (nextCursor == null ||
            nextCursor.isEmpty ||
            nextCursor.length > 512 ||
            nextCursor == cursor ||
            (next.queryParameters['limit'] ?? '20') != '20')) {
      throw const FormatException('Invalid next command cursor');
    }
    return SensorCommandPage(List.unmodifiable(commands), nextCursor);
  }

  @override
  Future<SensorCommand> get(String entityId, String commandId) async {
    final path = _path(entityId);
    if (!_validUuid(commandId)) {
      throw const FormatException('Invalid command ID');
    }
    final json = await _client.get('$path/$commandId');
    final command = SensorCommand.parse(json, entityId);
    if (command.commandId != commandId) {
      throw const FormatException('Wrong command ID');
    }
    return command;
  }
}

final sensorCommandRepositoryProvider = Provider<SensorCommandRepository>(
  (ref) => HttpSensorCommandRepository(ref.watch(apiClientProvider)),
);
