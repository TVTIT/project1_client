import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/config/app_config.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/core/utils/date_time_format.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/digital_twin_repository.dart';
import 'package:kite/features/digital_twin/data/sampling_snapshot.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/data/twin_detail.dart';
import 'package:kite/features/digital_twin/presentation/sampling_snapshot_card.dart';
import 'package:kite/features/digital_twin/presentation/sensor_command_panel.dart';
import 'package:kite/features/media/data/media_repository.dart';
import 'package:kite/features/media/presentation/gateway_videos_screen.dart';
import 'package:kite/features/realtime_telemetry/data/telemetry_ws_client.dart';
import 'package:kite/features/realtime_telemetry/presentation/realtime_telemetry_panel.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/shared/widgets/temporal_history_controls.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart';

String _expectedLocal24h(DateTime utc, {bool includeMicros = false}) {
  final l = utc.toLocal();
  final d = l.day.toString().padLeft(2, '0');
  final m = l.month.toString().padLeft(2, '0');
  final y = l.year.toString().padLeft(4, '0');
  final hh = l.hour.toString().padLeft(2, '0');
  final mm = l.minute.toString().padLeft(2, '0');
  final ss = l.second.toString().padLeft(2, '0');
  if (includeMicros) {
    final us = l.millisecond * 1000 + l.microsecond;
    if (us > 0) {
      return '$d/$m/$y $hh:$mm:$ss.${us.toString().padLeft(6, '0')}';
    }
  }
  return '$d/$m/$y $hh:$mm:$ss';
}

class _FakeCmdRepo implements SensorCommandRepository {
  _FakeCmdRepo(this.cmd);
  final SensorCommand cmd;
  @override
  Future<SensorCommand> get(String entityId, String commandId) async => cmd;
  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) async =>
      SensorCommandPage([cmd], null);
}

class _FakeMediaRepo implements MediaRepository {
  _FakeMediaRepo(this.clip);
  final MediaClip clip;
  @override
  Future<PlaybackGrant> grant(String gatewayId, String mediaId) =>
      throw UnimplementedError();
  @override
  Future<MediaPage> list(String gatewayId, {String? cursor}) async =>
      MediaPage([clip], null);
}

class _FakeWsAdapter implements TelemetryWsAdapter {
  final _ctrl = StreamController<dynamic>.broadcast();
  final List<String> sent = [];
  @override
  Future<void> close([int? code, String? reason]) => _ctrl.close();
  @override
  Future<void> connect(Uri uri, {required List<String> protocols}) async {}
  @override
  String? get negotiatedProtocol => telemetryWsSubprotocol;
  @override
  void sendText(String payload) => sent.add(payload);
  @override
  Stream<dynamic> get stream => _ctrl.stream;
  void emit(Map<String, dynamic> map) => _ctrl.add(jsonEncode(map));
}

class _FakeTwinRepo implements DigitalTwinRepository {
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
  }) async =>
      TwinTemporalResponse(id: entityId, type: 'Sensor', attrName: attrs);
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

  test('formatLocalDateTime formats UTC to local dd/MM/yyyy HH:mm:ss', () {
    final utc = DateTime.utc(2026, 11, 30, 10, 5, 9, 123, 456);
    expect(formatLocalDateTime(utc), _expectedLocal24h(utc));
    expect(
      formatLocalDateTime(utc, includeMicroseconds: true),
      _expectedLocal24h(utc, includeMicros: true),
    );
    expect(formatLocalDateTimeOrDash(null), '—');
  });

  test(
    'parseStrictLocalDate parses dd/MM/yyyy HH:mm:ss and rejects invalid',
    () {
      expect(
        parseStrictLocalDate('30/11/2026 17:05:09'),
        DateTime(2026, 11, 30, 17, 5, 9),
      );
      expect(
        parseStrictLocalDate('30/11/2026 09:15'),
        DateTime(2026, 11, 30, 9, 15),
      );
      expect(
        parseStrictLocalDate('30/11/2026 17:05:09.123456'),
        DateTime(2026, 11, 30, 17, 5, 9, 123, 456),
      );
      expect(parseStrictLocalDate('30/02/2026 12:00:00'), isNull);
      expect(parseStrictLocalDate('31/04/2026 12:00:00'), isNull);
      expect(parseStrictLocalDate('30/11/2026 25:00:00'), isNull);
    },
  );

  testWidgets('SamplingSnapshotCard displays dd/MM/yyyy HH:mm:ss local', (
    tester,
  ) async {
    final desiredAt = DateTime.utc(2026, 11, 30, 8, 15, 30);
    final confirmedAt = DateTime.utc(2026, 11, 30, 8, 16, 45);
    await tester.pumpWidget(
      ShadApp(
        locale: const Locale('vi'),
        supportedLocales: L.supportedLocales,
        localizationsDelegates: L.localizationsDelegates,
        home: Scaffold(
          body: SamplingSnapshotCard(
            snapshot: SamplingSnapshot(
              desiredIntervalMicros: BigInt.from(1000000),
              desiredVersion: '4',
              desiredAt: desiredAt,
              confirmedIntervalMicros: BigInt.from(1000000),
              confirmedVersion: '4',
              confirmedAt: confirmedAt,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(_expectedLocal24h(desiredAt)), findsOneWidget);
    expect(find.text(_expectedLocal24h(confirmedAt)), findsOneWidget);
    expect(find.textContaining('T08:15:30'), findsNothing);
  });

  testWidgets('SensorCommandPanel displays dd/MM/yyyy HH:mm:ss local', (
    tester,
  ) async {
    final issuedAt = DateTime.utc(2026, 11, 30, 9, 0, 5);
    final expiresAt = DateTime.utc(2026, 11, 30, 9, 5, 5);
    final auth = FakeAuthRepository();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(
          _FakeCmdRepo(
            SensorCommand(
              commandId: '00000000-0000-4000-8000-000000000001',
              entityId: 'urn:ngsi-ld:Sensor:gw:s1',
              status: 'pending',
              issuedAt: issuedAt,
              expiresAt: expiresAt,
            ),
          ),
        ),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'M', email: 'm@ex.com'),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShadApp(
          locale: Locale('vi'),
          supportedLocales: L.supportedLocales,
          localizationsDelegates: L.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SensorCommandPanel(entityId: 'urn:ngsi-ld:Sensor:gw:s1'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_expectedLocal24h(issuedAt)), findsOneWidget);
    expect(find.textContaining('2026-11-30T'), findsNothing);
  });

  testWidgets('GatewayVideosScreen displays dd/MM/yyyy HH:mm:ss local', (
    tester,
  ) async {
    AppConfig.currentForTesting = const AppConfig(
      backendApiBaseUrl: 'http://localhost/v1/',
      supabaseUrl: 'http://localhost',
      supabaseAnonKey: 'sb_publishable_test',
      environment: Environment.development,
      videoPlaybackOrigin: 'https://storage.example.com',
    );
    final capturedAt = DateTime.utc(2026, 11, 30, 7, 10, 20);
    final readyAt = DateTime.utc(2026, 11, 30, 7, 11, 30);
    final auth = FakeAuthRepository();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        mediaRepositoryProvider.overrideWithValue(
          _FakeMediaRepo(
            MediaClip(
              mediaId: '00000000-0000-4000-8000-000000000010',
              fileName: '00000000-0000-4000-8000-000000000010.mp4',
              capturedAt: capturedAt,
              readyAt: readyAt,
              sizeBytes: BigInt.from(1024),
            ),
          ),
        ),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'V', email: 'v@ex.com'),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShadApp(
          locale: Locale('vi'),
          supportedLocales: L.supportedLocales,
          localizationsDelegates: L.localizationsDelegates,
          home: Scaffold(body: GatewayVideosScreen(gatewayId: 'gw-1')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining(_expectedLocal24h(capturedAt)), findsOneWidget);
    expect(find.textContaining(_expectedLocal24h(readyAt)), findsOneWidget);
    expect(find.textContaining('2026-11-30T'), findsNothing);
  });

  testWidgets('RealtimeTelemetryPanel displays dd/MM/yyyy HH:mm:ss local', (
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
    final user = await auth.signInWithPassword(
      email: 'm@ex.com',
      password: 'pw',
    );
    final adapter = _FakeWsAdapter();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        telemetryWsAdapterFactoryProvider.overrideWithValue(() => adapter),
        digitalTwinRepositoryProvider.overrideWithValue(_FakeTwinRepo()),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container.read(sessionProvider.notifier).setSession(user);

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
    final req = jsonDecode(adapter.sent.first) as Map<String, dynamic>;
    adapter.emit({
      'protocol_version': 1,
      'message_type': 'ack',
      'request_id': req['request_id'],
      'action': 'subscribe',
      'targets': [
        {'gateway_id': 'gw', 'sensor_id': 's1'},
      ],
    });
    final nowUtc = DateTime.now().toUtc();
    final cleanUtc = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
      nowUtc.hour,
      nowUtc.minute,
      nowUtc.second,
    );
    adapter.emit({
      'protocol_version': 1,
      'message_type': 'telemetry',
      'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
      'gateway_id': 'gw',
      'sensor_id': 's1',
      'message_id': '00000000-0000-4000-8000-000000000001',
      'boot_id': '00000000-0000-4000-8000-000000000002',
      'first_sequence': '1',
      'sample_count': 1,
      'measured_at': cleanUtc.toIso8601String(),
      'sample_interval_us': 10000,
      'samples': [25.5],
    });
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text(_expectedLocal24h(cleanUtc)), findsOneWidget);
  });
}
