import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/auth/session.dart';
import 'package:kite/core/config/app_config.dart';
import 'package:kite/features/media/data/media_repository.dart';
import 'package:kite/features/media/presentation/gateway_videos_screen.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart';

class _FakeMediaRepo implements MediaRepository {
  int listCalls = 0;
  int grantCalls = 0;

  @override
  Future<PlaybackGrant> grant(String gatewayId, String mediaId) async {
    grantCalls++;
    return PlaybackGrant(
      Uri.parse(
        'https://storage.example.com/storage/v1/object/sign/media-video/$mediaId.mp4?token=a.b.c',
      ),
      DateTime.now().toUtc().add(const Duration(seconds: 120)),
    );
  }

  @override
  Future<MediaPage> list(String gatewayId, {String? cursor}) async {
    listCalls++;
    return MediaPage([
      MediaClip(
        mediaId: '00000000-0000-4000-8000-000000000010',
        fileName: '00000000-0000-4000-8000-000000000010.mp4',
        capturedAt: DateTime.utc(2026, 11, 30, 9),
        readyAt: DateTime.utc(2026, 11, 30, 9, 1),
        sizeBytes: BigInt.from(204800),
      ),
    ], null);
  }
}

void main() {
  tearDown(() => AppConfig.currentForTesting = null);

  testWidgets('GatewayVideosScreen shows unavailable when feature disabled', (
    tester,
  ) async {
    AppConfig.currentForTesting = const AppConfig(
      backendApiBaseUrl: 'http://localhost/v1/',
      supabaseUrl: 'http://localhost',
      supabaseAnonKey: 'sb_publishable_test',
      environment: Environment.development,
    );
    final auth = FakeAuthRepository();
    final mediaRepo = _FakeMediaRepo();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        mediaRepositoryProvider.overrideWithValue(mediaRepo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'Viewer', email: 'v@ex.com'),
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

    expect(
      find.text('Tính năng phát video đã lưu hiện không khả dụng.'),
      findsOneWidget,
    );
    expect(mediaRepo.listCalls, 0);
  });

  testWidgets('Selecting clip does not grant; Play requests grant once', (
    tester,
  ) async {
    AppConfig.currentForTesting = const AppConfig(
      backendApiBaseUrl: 'http://localhost/v1/',
      supabaseUrl: 'http://localhost',
      supabaseAnonKey: 'sb_publishable_test',
      environment: Environment.development,
      videoPlaybackOrigin: 'https://storage.example.com',
    );
    final auth = FakeAuthRepository();
    final mediaRepo = _FakeMediaRepo();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        mediaRepositoryProvider.overrideWithValue(mediaRepo),
      ],
    );
    addTearDown(() {
      container.dispose();
      auth.dispose();
    });
    container
        .read(sessionProvider.notifier)
        .setSession(
          const SessionUser(userId: 'u1', name: 'Viewer', email: 'v@ex.com'),
        );

    tester.view.physicalSize = const Size(1366, 768);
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
          home: Scaffold(body: GatewayVideosScreen(gatewayId: 'gw-1')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(mediaRepo.listCalls, 1);
    expect(mediaRepo.grantCalls, 0);

    await tester.tap(
      find.byKey(
        const ValueKey('video-clip-00000000-0000-4000-8000-000000000010'),
      ),
    );
    await tester.pumpAndSettle();
    expect(mediaRepo.grantCalls, 0);

    await tester.tap(find.byKey(const ValueKey('video-play-pause-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(mediaRepo.grantCalls, 1);
  });
}
