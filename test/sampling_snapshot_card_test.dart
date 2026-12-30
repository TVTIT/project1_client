import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/digital_twin/data/sampling_snapshot.dart';
import 'package:kite/features/digital_twin/presentation/sampling_snapshot_card.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('distinguishes desired and unconfirmed configuration', (
    tester,
  ) async {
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
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cấu hình lấy mẫu'), findsOneWidget);
    expect(find.text('1000000 µs'), findsOneWidget);
    expect(find.text('Chưa được xác nhận'), findsOneWidget);
  });
}
