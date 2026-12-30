import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/config/app_config.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/digital_twin_repository.dart';
import 'package:kite/features/digital_twin/data/twin_detail.dart';
import 'package:kite/features/realtime_telemetry/data/telemetry_ws_client.dart';
import 'package:kite/features/realtime_telemetry/presentation/realtime_telemetry_panel.dart';
import 'package:kite/features/realtime_telemetry/providers/realtime_telemetry_provider.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart';

class _FakeWsAdapter implements TelemetryWsAdapter {
  final _controller = StreamController<dynamic>.broadcast();
  final List<String> sent = [];
  bool closed = false;

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    await _controller.close();
  }

  @override
  Future<void> connect(Uri uri, {required List<String> protocols}) async {}

  @override
  String? get negotiatedProtocol => telemetryWsSubprotocol;

  @override
  void sendText(String payload) {
    sent.add(payload);
  }

  @override
  Stream<dynamic> get stream => _controller.stream;

  void emitJson(Map<String, dynamic> map) {
    _controller.add(jsonEncode(map));
  }
}

class _FakeTemporalRepo implements DigitalTwinRepository {
  @override
  Future<ApiResponse> createTwin(PostTwinEntityInput input) =>
      throw UnimplementedError();

  @override
  Future<TwinTemporalResponse> getSensorTemporal(
    String entityId, {
    required String attrs,
    required DateTime timeAt,
    required DateTime endTimeAt,
    String? aggrPeriodDuration,
    String? aggrMethods,
    int? maxPoints,
  }) async {
    return TwinTemporalResponse(
      id: 'urn:ngsi-ld:Sensor:gw:s1',
      type: 'Sensor',
      attrName: 'measurement',
    );
  }

  @override
  Future<TwinDetailPage> getTwinDetail(
    String entityId, {
    int relationshipLimit = 20,
    String? relationshipAfter,
  }) => throw UnimplementedError();

  @override
  Future<TwinStateResponse> getTwinState(String entityId) =>
      throw UnimplementedError();

  @override
  Future<ApiResponse> listTwins({
    EntityType? type,
    String? gatewayId,
    int? limit,
    String? cursor,
    bool simplified = true,
  }) => throw UnimplementedError();

  @override
  Future<PatchTwinResponseDto> patchTwinAttrs(
    String entityId,
    PatchTwinAttrsInput input,
  ) => throw UnimplementedError();
}

void main() {
  tearDown(() => AppConfig.currentForTesting = null);

  test(
    'parseTelemetryWsFrame rejects oversized frames and parses ACK/error',
    () {
      final huge = 'a' * (maxTelemetryWsFrameBytes + 1);
      expect(
        () => parseTelemetryWsFrame(huge, 'urn:ngsi-ld:Sensor:gw:s1'),
        throwsFormatException,
      );

      final ack = parseTelemetryWsFrame(
        jsonEncode({
          'protocol_version': 1,
          'message_type': 'ack',
          'request_id': 'sub-1',
          'action': 'subscribe',
          'targets': [
            {'gateway_id': 'gw', 'sensor_id': 's1'},
          ],
        }),
        'urn:ngsi-ld:Sensor:gw:s1',
      );
      expect(ack, isA<TelemetryAckFrame>());

      final err = parseTelemetryWsFrame(
        jsonEncode({
          'protocol_version': 1,
          'message_type': 'error',
          'error_code': 'UNAUTHORIZED',
          'error_message': 'denied',
        }),
        'urn:ngsi-ld:Sensor:gw:s1',
      );
      expect((err as TelemetryErrorFrame).errorCode, 'UNAUTHORIZED');
    },
  );

  test('downsampleRealtimeSamples caps points while preserving extremes', () {
    final now = DateTime.now().toUtc();
    final samples = List.generate(1200, (i) {
      final ts = now.add(Duration(milliseconds: i * 10));
      return RealtimeSample(
        epochMicros: BigInt.from(ts.millisecondsSinceEpoch) * BigInt.from(1000),
        timestamp: ts,
        value: i == 500 ? 999.0 : (i % 10).toDouble(),
        fromRest: false,
      );
    });
    final pts = downsampleRealtimeSamples(samples, maxPoints: 600);
    expect(pts.length, lessThanOrEqualTo(600));
    expect(pts.any((p) => p.value == 999.0), isTrue);
  });

  testWidgets('RealtimeTelemetryPanel buffers pre-ACK and renders after ACK', (
    tester,
  ) async {
    AppConfig.currentForTesting = const AppConfig(
      backendApiBaseUrl: 'http://localhost/v1/',
      supabaseUrl: 'http://localhost',
      supabaseAnonKey: 'sb_publishable_test',
      environment: Environment.development,
      backendWsUrl: 'ws://localhost/v1/ws',
    );
    final auth = FakeAuthRepository();
    final adapter = _FakeWsAdapter();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        telemetryWsAdapterFactoryProvider.overrideWithValue(() => adapter),
        digitalTwinRepositoryProvider.overrideWithValue(_FakeTemporalRepo()),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    final user = await auth.signInWithPassword(
      email: 'm@ex.com',
      password: 'pw',
    );
    container.read(sessionProvider.notifier).setSession(user);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShadApp(
          locale: Locale('vi'),
          supportedLocales: L.supportedLocales,
          localizationsDelegates: L.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RealtimeTelemetryPanel(
                sensorUrn: 'urn:ngsi-ld:Sensor:gw:s1',
                unit: '°C',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(adapter.sent.length, 1);
    final req = jsonDecode(adapter.sent.first) as Map<String, dynamic>;
    final reqId = req['request_id'] as String;

    // Emit telemetry BEFORE ACK: must NOT be displayed yet.
    final nowIso = DateTime.now().toUtc().toIso8601String();
    adapter.emitJson({
      'protocol_version': 1,
      'message_type': 'telemetry',
      'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
      'gateway_id': 'gw',
      'sensor_id': 's1',
      'message_id': '00000000-0000-4000-8000-000000000001',
      'boot_id': '00000000-0000-4000-8000-000000000002',
      'first_sequence': '1',
      'sample_count': 1,
      'measured_at': nowIso,
      'sample_interval_us': 10000,
      'samples': [42.5],
    });
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('42.5000'), findsNothing);

    // Emit matching ACK: buffered batch flushes & displays.
    adapter.emitJson({
      'protocol_version': 1,
      'message_type': 'ack',
      'request_id': reqId,
      'action': 'subscribe',
      'targets': [
        {'gateway_id': 'gw', 'sensor_id': 's1'},
      ],
    });
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('42.5000'), findsOneWidget);
  });
}
