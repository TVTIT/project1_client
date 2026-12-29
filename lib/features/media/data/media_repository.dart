import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/link_header.dart';
import '../../gateways/data/gateway_dto.dart';

final _mediaIdPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

bool _validMediaId(Object? value) =>
    value is String &&
    _mediaIdPattern.hasMatch(value) &&
    value != '00000000-0000-0000-0000-000000000000';

class MediaClip {
  const MediaClip({
    required this.mediaId,
    required this.fileName,
    required this.capturedAt,
    required this.readyAt,
    required this.sizeBytes,
  });

  final String mediaId;
  final String fileName;
  final DateTime capturedAt;
  final DateTime readyAt;
  final BigInt sizeBytes;

  factory MediaClip.parse(Object? row) {
    if (row is! Map<String, dynamic> ||
        !_validMediaId(row['media_id']) ||
        row['file_name'] != '${row['media_id']}.mp4' ||
        row['captured_at'] is! String ||
        row['ready_at'] is! String) {
      throw const FormatException('Invalid media entry');
    }
    final captured = DateTime.tryParse(row['captured_at'] as String);
    final ready = DateTime.tryParse(row['ready_at'] as String);
    final size = row['size_bytes'];
    final sizeBytes = switch (size) {
      int n => BigInt.from(n),
      BigInt n => n,
      _ => null,
    };
    if (captured == null ||
        ready == null ||
        sizeBytes == null ||
        sizeBytes < BigInt.zero) {
      throw const FormatException('Invalid media metadata');
    }
    return MediaClip(
      mediaId: row['media_id'] as String,
      fileName: row['file_name'] as String,
      capturedAt: captured.toUtc(),
      readyAt: ready.toUtc(),
      sizeBytes: sizeBytes,
    );
  }
}

class MediaPage {
  const MediaPage(this.items, this.nextCursor);
  final List<MediaClip> items;
  final String? nextCursor;
}

/// The signed URI must never be logged, persisted, or placed into a route.
class PlaybackGrant {
  const PlaybackGrant(this.url, this.expiresAt);
  final Uri url;
  final DateTime expiresAt;
}

abstract interface class MediaRepository {
  Future<MediaPage> list(String gatewayId, {String? cursor});
  Future<PlaybackGrant> grant(String gatewayId, String mediaId);
}

class HttpMediaRepository implements MediaRepository {
  const HttpMediaRepository(this._client, {required this.playbackOrigin});
  final ApiClient _client;
  final String playbackOrigin;

  String _path(String gatewayId) {
    if (!isValidGatewayId(gatewayId)) {
      throw const FormatException('Invalid Gateway ID');
    }
    return 'gateways/$gatewayId/media';
  }

  @override
  Future<MediaPage> list(String gatewayId, {String? cursor}) async {
    if (cursor != null && (cursor.isEmpty || cursor.length > 2048)) {
      throw const FormatException('Invalid media cursor');
    }
    final path = _path(gatewayId);
    final query = {'limit': '50', 'cursor': ?cursor};
    final request = _client.buildUri(path, query);
    final response = await _client.getEnvelope(path, queryParams: query);
    final raw = response.asList;
    if (raw.length > 50) throw const FormatException('Media page too large');
    final items = raw.map(MediaClip.parse).toList(growable: false);
    if (items.map((item) => item.mediaId).toSet().length != items.length) {
      throw const FormatException('Duplicate media ID');
    }
    final next = SafeLinkParser.resolveAndValidateNextLink(
      rawLinkHeader: response.link,
      requestUri: request,
      baseUri: request,
      expectedPath: request.path,
      allowedQueryParams: const {'limit', 'cursor'},
    );
    final nextCursor = next?.queryParameters['cursor'];
    if (next != null &&
        (nextCursor == null ||
            nextCursor.isEmpty ||
            nextCursor.length > 2048 ||
            nextCursor == cursor ||
            (next.queryParameters['limit'] ?? '50') != '50')) {
      throw const FormatException('Invalid media pagination');
    }
    return MediaPage(List.unmodifiable(items), nextCursor);
  }

  @override
  Future<PlaybackGrant> grant(String gatewayId, String mediaId) async {
    final path = _path(gatewayId);
    if (!_validMediaId(mediaId)) {
      throw const FormatException('Invalid media ID');
    }
    final response = await _client.post('$path/$mediaId/playback-url');
    final rawUrl = response.data['url'];
    final rawExpiry = response.data['expires_at'];
    if (rawUrl is! String || rawExpiry is! String) {
      throw const FormatException('Invalid playback grant');
    }
    final url = Uri.tryParse(rawUrl);
    final expiry = DateTime.tryParse(rawExpiry);
    final token = url?.queryParametersAll['token'];
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.origin != playbackOrigin ||
        url.userInfo.isNotEmpty ||
        url.hasFragment ||
        url.path != '/storage/v1/object/sign/media-video/$mediaId.mp4' ||
        url.queryParametersAll.length != 1 ||
        token == null ||
        token.length != 1 ||
        !RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$')
            .hasMatch(token.single) ||
        expiry == null ||
        !expiry.isAfter(DateTime.now().toUtc())) {
      throw const FormatException('Invalid playback grant');
    }
    return PlaybackGrant(url, expiry.toUtc());
  }
}

final mediaRepositoryProvider = Provider<MediaRepository>((ref) {
  final origin = AppConfig.current.videoPlaybackOrigin;
  if (origin == null) throw StateError('Playback is not configured');
  return HttpMediaRepository(
    ref.watch(apiClientProvider),
    playbackOrigin: origin,
  );
});
