import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/core/network/api_client.dart';
import 'package:kite/features/media/data/media_repository.dart';

import 'session_test.dart';

const mediaId = '01234567-89ab-cdef-0123-456789abcdef';

void main() {
  late FakeAuthRepository auth;
  late HttpMediaRepository repo;
  final requests = <http.Request>[];
  Object response = <Object>[];
  String? link;
  setUp(() async {
    auth = FakeAuthRepository();
    await auth.signInWithPassword(email: 'member@example.com', password: 'pwd');
    requests.clear();
    response = <Object>[];
    link = null;
    repo = HttpMediaRepository(
      ApiClient(
        authRepository: auth,
        baseUrl: 'https://api.example/v1/',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(response),
            200,
            headers: {if (link != null) 'link': link!},
          );
        }),
      ),
      playbackOrigin: 'https://video.example',
    );
  });
  tearDown(() => auth.dispose());

  test('lists real clips and validates pagination', () async {
    response = [
      {
        'media_id': mediaId,
        'file_name': '$mediaId.mp4',
        'captured_at': '2026-11-30T00:00:00Z',
        'ready_at': '2026-11-30T00:00:01Z',
        'size_bytes': 123,
      },
    ];
    link = '</v1/gateways/gw/media?limit=50&cursor=next>; rel="next"';
    final page = await repo.list('gw');
    expect(page.items.single.mediaId, mediaId);
    expect(page.nextCursor, 'next');
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/v1/gateways/gw/media');
  });

  test('playback grant uses empty POST and rejects wrong origin', () async {
    response = {
      'url':
          'https://video.example/storage/v1/object/sign/media-video/$mediaId.mp4?token=abc.def.ghi',
      'expires_at': '2099-11-30T00:00:00Z',
    };
    final grant = await repo.grant('gw', mediaId);
    expect(grant.url.host, 'video.example');
    expect(requests.single.method, 'POST');
    expect(requests.single.body, isEmpty);
    response = {
      'url':
          'https://evil.example/storage/v1/object/sign/media-video/$mediaId.mp4?token=abc.def.ghi',
      'expires_at': '2099-11-30T00:00:00Z',
    };
    await expectLater(repo.grant('gw', mediaId), throwsFormatException);
  });
}
