import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/features/digital_twin/data/sensor_command_repository.dart';
import 'package:kite/features/digital_twin/presentation/sensor_command_panel.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart';

class PanelCommands implements SensorCommandRepository {
  int calls = 0;
  bool includeCommand = false;
  int detailCalls = 0;
  SensorCommand? overrideCommand;
  static final command = SensorCommand(
    commandId: '00000000-0000-4000-8000-000000000001',
    entityId: 'urn:ngsi-ld:Sensor:gw:s1',
    status: 'succeeded', // A terminal command does not trigger polling.
    issuedAt: DateTime.utc(2026, 11, 30),
    expiresAt: DateTime.utc(2026, 12),
  );
  @override
  Future<SensorCommandPage> list(String entityId, {String? cursor}) async {
    calls++;
    return SensorCommandPage(
      includeCommand ? [overrideCommand ?? command] : [],
      null,
    );
  }

  @override
  Future<SensorCommand> get(String entityId, String commandId) async {
    detailCalls++;
    return overrideCommand ?? command;
  }
}

void main() {
  testWidgets('member sees empty history without sending a mutation', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    final repo = PanelCommands();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u1',
            name: 'Member',
            email: 'a@example.com',
          ),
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
    expect(find.text('Lịch sử lệnh'), findsOneWidget);
    expect(find.text('Chưa có lệnh nào.'), findsOneWidget);
    expect(repo.calls, 1);
  });

  testWidgets('opens command detail on demand', (tester) async {
    final auth = FakeAuthRepository();
    final repo = PanelCommands()..includeCommand = true;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        sensorCommandRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(
            userId: 'u1',
            name: 'Member',
            email: 'a@example.com',
          ),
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
    expect(repo.detailCalls, 0);
    await tester.tap(find.text('Xem chi tiết'));
    await tester.pumpAndSettle();
    expect(repo.detailCalls, 1);
    expect(find.text('Chi tiết lệnh'), findsOneWidget);
  });

  testWidgets(
    'legacy acknowledged state is not presented as confirmed receipt',
    (tester) async {
      final auth = FakeAuthRepository();
      final repo = PanelCommands()
        ..includeCommand = true
        ..overrideCommand = SensorCommand(
          commandId: '00000000-0000-4000-8000-000000000001',
          entityId: 'urn:ngsi-ld:Sensor:gw:s1',
          status: 'acknowledged',
          issuedAt: DateTime.utc(2026),
          expiresAt: DateTime.utc(2027),
        );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          sensorCommandRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(() {
        container.dispose();
        auth.dispose();
      });
      container
          .read(sessionProvider.notifier)
          .setSession(
            const SessionUser(
              userId: 'u1',
              name: 'Member',
              email: 'a@example.com',
            ),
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
      await tester.tap(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      expect(find.text('acknowledged'), findsNothing);
      expect(find.text('Chưa xác định'), findsAtLeastNWidgets(1));
    },
  );
}
