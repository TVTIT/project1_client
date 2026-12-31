import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/digital_twin/data/digital_twin_dto.dart';
import 'package:kite/features/digital_twin/data/digital_twin_repository.dart';
import 'package:kite/features/digital_twin/data/twin_detail.dart';
import 'package:kite/features/digital_twin/presentation/twin_detail_screen.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

class _FakeTwinStateRepo implements DigitalTwinRepository {
  @override
  Future<TwinDetailPage> getTwinDetail(
    String entityId, {
    int relationshipLimit = 20,
    String? relationshipAfter,
  }) async {
    final parsed = EntityUrn.parse(entityId);
    return TwinDetailPage(
      TwinDetail(
        entity: parsed,
        name: const TwinProperty('Temp Sensor'),
        measurement: TwinProperty(
          25.5,
          unitCode: 'CEL',
          observedAt: DateTime.utc(2026, 10, 19, 8, 30),
        ),
      ),
      null,
    );
  }

  @override
  Future<TwinStateResponse> getTwinState(String entityId) async {
    return TwinStateResponse(
      id: entityId,
      type: 'Sensor',
      gatewayId: 'gw-1',
      reportedState: {
        'unit': '°C',
        'value': 25.5,
        'sequence_num': 98765,
        'sample_interval_us': BigInt.from(1000000),
        'configuration': {
          'sample_interval_us': BigInt.from(2000000),
          'desired_version': '12',
          'applied_at': '2026-10-19T08:30:00Z',
        },
      },
      desiredState: {'sample_interval_us': BigInt.from(500000)},
      reportedVersion: '3',
      desiredVersion: '4',
      lastReportedAt: DateTime.utc(2026, 10, 19, 8, 30),
      lastDesiredAt: DateTime.utc(2026, 10, 19, 8, 25),
      updatedAt: DateTime.utc(2026, 10, 19, 8, 31),
    );
  }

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
  Future<ApiResponse> listTwins({
    EntityType? type,
    String? gatewayId,
    int? limit,
    String? cursor,
    bool simplified = true,
  }) => throw UnimplementedError();

  @override
  Future<ApiResponse> createTwin(PostTwinEntityInput input) =>
      throw UnimplementedError();

  @override
  Future<PatchTwinResponseDto> patchTwinAttrs(
    String entityId,
    PatchTwinAttrsInput input,
  ) => throw UnimplementedError();
}

void main() {
  const sensorUrn = 'urn:ngsi-ld:Sensor:gw-1:sensor-1';

  Widget wrapWidget(Widget child, ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: ShadApp(
        localizationsDelegates: L.localizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('vi'),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets(
    'TwinDetailScreen shows back icon, URN title, parsed state fields, and no (UTC) labels',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          digitalTwinRepositoryProvider.overrideWithValue(_FakeTwinStateRepo()),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(sessionProvider.notifier)
          .setSession(
            const SessionUser(
              userId: 'user-1',
              name: 'Tester',
              email: 'test@example.com',
            ),
          );

      await tester.pumpWidget(
        wrapWidget(const TwinDetailScreen(entityId: sensorUrn), container),
      );
      await tester.pumpAndSettle();

      // 1. Back button has arrow_back icon and Vietnamese label.
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.text('Về danh sách bản sao số'), findsOneWidget);

      // 2. Main heading uses URN instead of "Mở bản sao số".
      expect(find.text('Mở bản sao số'), findsNothing);
      expect(find.text(sensorUrn), findsAtLeastNWidgets(1));

      // Info tab time label has no (UTC).
      expect(find.text('Thời điểm đo'), findsOneWidget);
      expect(find.textContaining('(UTC)'), findsNothing);

      // 3. Switch to State tab and verify parsed state fields + no (UTC).
      await tester.tap(find.byKey(const ValueKey('twin-tab-1')));
      await tester.pumpAndSettle();

      expect(find.text('Trạng thái báo cáo'), findsOneWidget);
      expect(find.text('Trạng thái mong muốn'), findsOneWidget);
      expect(find.text('Đơn vị'), findsOneWidget);
      expect(find.text('°C'), findsOneWidget);
      expect(find.text('Giá trị'), findsOneWidget);
      expect(find.text('25.5'), findsOneWidget);
      expect(find.text('Chu kỳ lấy mẫu'), findsAtLeastNWidgets(2));
      expect(find.text('1000000 µs'), findsOneWidget);
      expect(find.text('2000000 µs'), findsOneWidget);
      expect(find.text('500000 µs'), findsOneWidget);
      expect(find.text('Cấu hình'), findsOneWidget);
      expect(find.text('Phiên bản mong muốn'), findsOneWidget);
      expect(find.text('Thời điểm áp dụng'), findsOneWidget);

      // Hidden technical fields are not shown.
      expect(find.text('Sequence num'), findsNothing);
      expect(find.text('98765'), findsNothing);

      // No raw JSON braces rendered for reported_state / desired_state.
      expect(find.textContaining('"unit"'), findsNothing);
      expect(find.textContaining('"sample_interval_us"'), findsNothing);

      // Time labels do not contain (UTC).
      expect(find.text('Báo cáo gần nhất'), findsOneWidget);
      expect(find.text('Yêu cầu gần nhất'), findsOneWidget);
      expect(find.text('Cập nhật'), findsOneWidget);
      expect(find.textContaining('(UTC)'), findsNothing);
    },
  );
}
