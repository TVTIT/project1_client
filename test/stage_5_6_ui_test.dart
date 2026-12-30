import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/config/app_config.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/digital_twin_repository.dart';
import 'package:kite/features/digital_twin/data/sampling_frequency.dart';
import 'package:kite/features/digital_twin/data/sampling_snapshot.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/data/sensor_control_preflight.dart';
import 'package:kite/features/digital_twin/data/sensor_control_repository.dart';
import 'package:kite/features/digital_twin/data/twin_detail.dart';
import 'package:kite/features/digital_twin/presentation/sampling_change_dialog.dart';
import 'package:kite/features/digital_twin/presentation/sampling_snapshot_card.dart';
import 'package:kite/features/digital_twin/presentation/sensor_command_panel.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart';

class _FakePreflight implements ControlPreflight {
  @override
  Future<bool> canRetry(String entityId) async => true;

  @override
  Future<bool> canSubmit(String entityId, String expectedVersion) async => true;
}

class _FakeControlRepo implements SensorControlRepository {
  int updateCalls = 0;
  int cancelCalls = 0;
  SamplingReceipt? nextReceipt;

  @override
  Future<void> cancel(String entityId, String commandId) async {
    cancelCalls++;
  }

  @override
  Future<SamplingReceipt> updateSampling(
    String entityId,
    SamplingFrequency frequency, {
    required String expectedVersion,
    required String idempotencyKey,
  }) async {
    updateCalls++;
    return nextReceipt ??
        const SamplingReceipt(status: 'unchanged', desiredVersion: '5');
  }
}

class _FakeCommandsRepo implements SensorCommandRepository {
  _FakeCommandsRepo(this.command);
  SensorCommand command;

  @override
  Future<SensorCommand> get(String entityId, String commandId) async => command;

  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) async =>
      SensorCommandPage([command], null);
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
  }) => throw UnimplementedError();

  @override
  Future<TwinDetailPage> getTwinDetail(
    String entityId, {
    int relationshipLimit = 20,
    String? relationshipAfter,
  }) => throw UnimplementedError();

  @override
  Future<TwinStateResponse> getTwinState(String entityId) async =>
      TwinStateResponse(
        id: entityId,
        type: 'Sensor',
        gatewayId: 'gw',
        reportedState: const {},
        desiredState: const {'sample_interval_us': 1000000},
        reportedVersion: '1',
        desiredVersion: '5',
      );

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
    'SamplingFrequency.parseUserInput supports vi comma & rejects groups',
    () {
      final freq = SamplingFrequency.parseUserInput(
        ' 1,5 ',
        allowCommaDecimal: true,
      );
      expect(freq.jsonNumber, '1.5');
      expect(freq.intervalMicros, BigInt.from(666667));

      expect(
        () => SamplingFrequency.parseUserInput(
          '1,000,000',
          allowCommaDecimal: true,
        ),
        throwsFormatException,
      );
      expect(
        SamplingFrequency.parseUserInput(
          '1.5',
          allowCommaDecimal: false,
        ).jsonNumber,
        '1.5',
      );
      expect(
        () => SamplingFrequency.parseUserInput('1,5', allowCommaDecimal: false),
        throwsFormatException,
      );
    },
  );

  test(
    'SensorCommand.parse reads Stage 6 lineage and reconciliation fields',
    () {
      final cmd = SensorCommand.parse({
        'command_id': '00000000-0000-4000-8000-000000000001',
        'entity_id': 'urn:ngsi-ld:Sensor:gw:s1',
        'status': 'cancelled',
        'desired_version': '5',
        'attempt_count': 0,
        'issued_at': '2026-11-30T10:00:00Z',
        'expires_at': '2026-11-30T10:05:00Z',
        'cancelled_at': '2026-11-30T10:01:00Z',
        'retry_stop_reason': 'cancelled',
        'origin': 'client',
        'root_command_id': '00000000-0000-4000-8000-000000000001',
        'current_reconciliation': {
          'decision': 'in_sync',
          'reconciled_at': '2026-11-30T10:02:00Z',
        },
      }, 'urn:ngsi-ld:Sensor:gw:s1');

      expect(cmd.attemptCount, 0);
      expect(cmd.cancelledAt, DateTime.utc(2026, 11, 30, 10, 1));
      expect(cmd.retryStopReason, 'cancelled');
      expect(cmd.origin, 'client');
      expect(cmd.currentReconciliation?.decision, 'in_sync');
    },
  );

  testWidgets('SamplingSnapshotCard shows change button only for writer', (
    tester,
  ) async {
    final snap = SamplingSnapshot(
      desiredIntervalMicros: BigInt.from(1000000),
      desiredVersion: '5',
    );
    await tester.pumpWidget(
      ShadApp(
        locale: const Locale('vi'),
        supportedLocales: L.supportedLocales,
        localizationsDelegates: L.localizationsDelegates,
        home: Scaffold(
          body: SamplingSnapshotCard(snapshot: snap, canWrite: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sampling-change-btn')), findsNothing);

    await tester.pumpWidget(
      ShadApp(
        locale: const Locale('vi'),
        supportedLocales: L.supportedLocales,
        localizationsDelegates: L.localizationsDelegates,
        home: Scaffold(
          body: SamplingSnapshotCard(
            snapshot: snap,
            canWrite: true,
            onChangeFrequency: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sampling-change-btn')), findsOneWidget);
  });

  testWidgets('SamplingChangeDialog validates input and submits intent', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    final controlRepo = _FakeControlRepo();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorControlPreflightProvider.overrideWithValue(_FakePreflight()),
        sensorControlRepositoryProvider.overrideWithValue(controlRepo),
        digitalTwinRepositoryProvider.overrideWithValue(_FakeTwinRepo()),
        sensorCommandRepositoryProvider.overrideWithValue(
          _FakeCommandsRepo(
            SensorCommand(
              commandId: '00000000-0000-4000-8000-000000000001',
              entityId: 'urn:ngsi-ld:Sensor:gw:s1',
              status: 'succeeded',
              issuedAt: DateTime.utc(2026, 11, 30),
              expiresAt: DateTime.utc(2026, 12, 1),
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
          const SessionUser(userId: 'u1', name: 'Owner', email: 'o@ex.com'),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ShadApp(
          locale: const Locale('vi'),
          supportedLocales: L.supportedLocales,
          localizationsDelegates: L.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSamplingChangeDialog(
                  context,
                  entityId: 'urn:ngsi-ld:Sensor:gw:s1',
                  snapshot: SamplingSnapshot(
                    desiredIntervalMicros: BigInt.from(1000000),
                    desiredVersion: '5',
                  ),
                ),
                child: const Text('Change'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('sampling-frequency-input')),
      '2,5',
    );
    await tester.pump();
    expect(find.textContaining('400000 µs'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sampling-confirm-submit-btn')));
    await tester.pumpAndSettle();
    expect(controlRepo.updateCalls, 1);
  });

  testWidgets('CommandDetailDialog shows cancel only when attemptCount == 0', (
    tester,
  ) async {
    AppConfig.currentForTesting = const AppConfig(
      backendApiBaseUrl: 'http://localhost/v1/',
      supabaseUrl: 'http://localhost',
      supabaseAnonKey: 'sb_publishable_test',
      environment: Environment.development,
      sensorControlEnabled: true,
      commandCancelEnabled: true,
    );
    final auth = FakeAuthRepository();
    final controlRepo = _FakeControlRepo();
    final cmdRepo = _FakeCommandsRepo(
      SensorCommand(
        commandId: '00000000-0000-4000-8000-000000000001',
        entityId: 'urn:ngsi-ld:Sensor:gw:s1',
        status: 'pending',
        attemptCount: 0,
        issuedAt: DateTime.now().toUtc(),
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(cmdRepo),
        sensorControlRepositoryProvider.overrideWithValue(controlRepo),
        digitalTwinRepositoryProvider.overrideWithValue(_FakeTwinRepo()),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'Owner', email: 'o@ex.com'),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ShadApp(
          locale: const Locale('vi'),
          supportedLocales: L.supportedLocales,
          localizationsDelegates: L.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCommandDetailDialog(
                  context,
                  entityId: 'urn:ngsi-ld:Sensor:gw:s1',
                  commandId: '00000000-0000-4000-8000-000000000001',
                  canWrite: true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cancel-command-btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cancel-command-btn')));
    await tester.pumpAndSettle();
    expect(
      find.text('Hủy trước khi gửi; cấu hình mong muốn vẫn được giữ.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('confirm-cancel-command-btn')));
    await tester.pumpAndSettle();
    expect(controlRepo.cancelCalls, 1);
  });
}
