import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/network/web_safe_json.dart';
import '../../digital_twin/data/digital_twin_dto.dart';
import 'realtime_batch.dart';

const int maxTelemetryWsFrameBytes = 66560;
const int maxControlWsFrameBytes = 4096;
const String telemetryWsSubprotocol = 'iot.telemetry.v1';

abstract interface class TelemetryWsAdapter {
  Future<void> connect(Uri uri, {required List<String> protocols});
  String? get negotiatedProtocol;
  Stream<dynamic> get stream;
  void sendText(String payload);
  Future<void> close([int? code, String? reason]);
}

class WebSocketChannelAdapter implements TelemetryWsAdapter {
  WebSocketChannel? _channel;

  @override
  Future<void> connect(Uri uri, {required List<String> protocols}) async {
    final channel = WebSocketChannel.connect(uri, protocols: protocols);
    _channel = channel;
    await channel.ready;
  }

  @override
  String? get negotiatedProtocol => _channel?.protocol;

  @override
  Stream<dynamic> get stream =>
      _channel?.stream ?? const Stream<dynamic>.empty();

  @override
  void sendText(String payload) {
    _channel?.sink.add(payload);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    final ch = _channel;
    _channel = null;
    if (ch == null) return;
    try {
      await ch.sink.close(code, reason);
    } catch (_) {
      // Ignore close errors during teardown.
    }
  }
}

sealed class TelemetryWsFrame {
  const TelemetryWsFrame();
}

class TelemetryAckFrame extends TelemetryWsFrame {
  const TelemetryAckFrame({
    required this.requestId,
    required this.action,
    required this.gatewayId,
    required this.sensorId,
  });

  final String requestId;
  final String action;
  final String gatewayId;
  final String? sensorId;
}

class TelemetryErrorFrame extends TelemetryWsFrame {
  const TelemetryErrorFrame({
    this.requestId,
    required this.errorCode,
    required this.errorMessage,
    this.field,
  });

  final String? requestId;
  final String errorCode;
  final String errorMessage;
  final String? field;
}

class TelemetryDataFrame extends TelemetryWsFrame {
  const TelemetryDataFrame(this.batch);
  final RealtimeBatch batch;
}

String buildControlWsFrame({
  required String requestId,
  required String action,
  required String gatewayId,
  required String sensorId,
}) {
  if (requestId.isEmpty || requestId.length > 64) {
    throw const FormatException('Invalid WebSocket request_id');
  }
  if (action != 'subscribe' && action != 'unsubscribe') {
    throw const FormatException('Invalid WebSocket action');
  }
  final payload = jsonEncode({
    'protocol_version': 1,
    'request_id': requestId,
    'action': action,
    'targets': [
      {'gateway_id': gatewayId, 'sensor_id': sensorId},
    ],
  });
  if (utf8.encode(payload).length > maxControlWsFrameBytes) {
    throw const FormatException('Control frame exceeds 4096 bytes');
  }
  return payload;
}

TelemetryWsFrame parseTelemetryWsFrame(dynamic raw, String expectedEntityId) {
  if (raw is! String) {
    throw const FormatException('Expected JSON text frame');
  }
  if (utf8.encode(raw).length > maxTelemetryWsFrameBytes) {
    throw const FormatException('Telemetry frame exceeds 66560 bytes');
  }
  final decoded = webSafeJsonDecode(raw);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Telemetry frame must be JSON object');
  }
  if (decoded['protocol_version'] != 1) {
    throw const FormatException('Unsupported telemetry protocol_version');
  }
  final messageType = decoded['message_type'];
  if (messageType == 'ack') {
    final requestId = decoded['request_id'];
    final action = decoded['action'];
    final targets = decoded['targets'];
    if (requestId is! String ||
        requestId.isEmpty ||
        (action != 'subscribe' && action != 'unsubscribe') ||
        targets is! List ||
        targets.length != 1 ||
        targets.first is! Map) {
      throw const FormatException('Invalid ACK frame');
    }
    final target = targets.first as Map;
    final gw = target['gateway_id'];
    final sensor = target['sensor_id'];
    if (gw is! String ||
        gw.isEmpty ||
        (sensor != null && (sensor is! String || sensor.isEmpty))) {
      throw const FormatException('Invalid ACK target');
    }
    return TelemetryAckFrame(
      requestId: requestId,
      action: action as String,
      gatewayId: gw,
      sensorId: sensor as String?,
    );
  }
  if (messageType == 'error') {
    final code = decoded['error_code'];
    final msg = decoded['error_message'];
    final reqId = decoded['request_id'];
    final field = decoded['field'];
    if (code is! String ||
        code.isEmpty ||
        msg is! String ||
        (reqId != null && reqId is! String) ||
        (field != null && field is! String)) {
      throw const FormatException('Invalid error frame');
    }
    return TelemetryErrorFrame(
      requestId: reqId as String?,
      errorCode: code,
      errorMessage: msg,
      field: field as String?,
    );
  }
  if (messageType == 'telemetry') {
    final expected = EntityUrn.parse(expectedEntityId);
    if (expected.type != EntityType.sensor) {
      throw const FormatException('Expected sensor entity');
    }
    final batch = RealtimeBatch.parse(decoded, expectedEntityId);
    return TelemetryDataFrame(batch);
  }
  throw const FormatException('Unknown telemetry message_type');
}

typedef TelemetryWsAdapterFactory = TelemetryWsAdapter Function();

final telemetryWsAdapterFactoryProvider = Provider<TelemetryWsAdapterFactory>(
  (_) => WebSocketChannelAdapter.new,
);
