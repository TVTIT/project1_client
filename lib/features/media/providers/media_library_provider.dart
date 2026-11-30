import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../gateways/data/gateway_dto.dart';
import '../data/media_repository.dart';

class MediaLibraryState {
  const MediaLibraryState({
    this.items = const [],
    this.nextCursor,
    this.loading = false,
    this.error,
    this.unavailable = false,
    this.denied = false,
    this.atCapacity = false,
    this.loaded = false,
  });

  final List<MediaClip> items;
  final String? nextCursor;
  final bool loading;
  final Object? error;
  final bool unavailable;
  final bool denied;
  final bool atCapacity;
  final bool loaded;
}

class MediaLibraryNotifier extends Notifier<MediaLibraryState> {
  MediaLibraryNotifier(this.gatewayId);
  final String gatewayId;

  int _sequence = 0;
  int _pages = 0;
  final _cursors = <String>{};

  @override
  MediaLibraryState build() {
    ref.watch(sessionProvider.select((s) => (s.status, s.user?.userId)));
    _sequence++;
    _pages = 0;
    _cursors.clear();
    return const MediaLibraryState();
  }

  Future<void> load() async {
    _sequence++;
    _pages = 0;
    _cursors.clear();
    await _fetch();
  }

  Future<void> loadMore() async {
    if (state.loading || state.nextCursor == null || state.atCapacity) return;
    await _fetch(cursor: state.nextCursor);
  }

  void clearForDenial(Object error) {
    _sequence++;
    _pages = 0;
    _cursors.clear();
    state = MediaLibraryState(denied: true, error: error);
  }

  Future<void> _fetch({String? cursor}) async {
    if (!ref.read(sessionProvider).isAuthenticated) return;
    final origin = AppConfig.currentOrNull?.videoPlaybackOrigin;
    if (origin == null || origin.isEmpty) {
      state = const MediaLibraryState(unavailable: true);
      return;
    }
    if (!isValidGatewayId(gatewayId)) {
      state = const MediaLibraryState(denied: true);
      return;
    }
    final before = state;
    final seq = ++_sequence;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final userId = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        seq == _sequence &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        userId == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated;

    state = MediaLibraryState(
      items: before.items,
      nextCursor: cursor,
      loading: true,
      loaded: before.loaded,
    );

    try {
      final page = await ref
          .read(mediaRepositoryProvider)
          .list(gatewayId, cursor: cursor);
      if (!current()) return;
      final prior = cursor == null ? <MediaClip>[] : before.items;
      final seen = prior.map((e) => e.mediaId).toSet();
      if (page.items.any((e) => !seen.add(e.mediaId))) {
        throw const FormatException('Duplicate media across pages');
      }
      if (cursor != null) _cursors.add(cursor);
      if (page.nextCursor != null &&
          (_cursors.contains(page.nextCursor) || page.items.isEmpty)) {
        throw const FormatException('Media pagination made no progress');
      }
      _pages++;
      final atCapacity = _pages >= 20 && page.nextCursor != null;
      state = MediaLibraryState(
        items: List.unmodifiable([...prior, ...page.items]),
        nextCursor: atCapacity ? null : page.nextCursor,
        atCapacity: atCapacity,
        loaded: true,
      );
    } catch (error) {
      if (!current()) return;
      final denied =
          error is ApiException &&
          (error.isUnauthorized || error.isForbidden || error.isNotFound);
      state = MediaLibraryState(
        items: denied ? const [] : before.items,
        nextCursor: denied ? null : cursor,
        error: error,
        denied: denied,
        loaded: !denied && before.loaded,
      );
    }
  }
}

final mediaLibraryProvider = NotifierProvider.autoDispose
    .family<MediaLibraryNotifier, MediaLibraryState, String>(
      MediaLibraryNotifier.new,
    );

class MediaPlaybackState {
  const MediaPlaybackState({
    this.selectedClip,
    this.grant,
    this.grantLoading = false,
    this.grantError,
    this.generation = 0,
  });

  final MediaClip? selectedClip;
  final PlaybackGrant? grant;
  final bool grantLoading;
  final Object? grantError;
  final int generation;

  bool get hasValidGrant {
    final g = grant;
    if (g == null) return false;
    return g.expiresAt.difference(DateTime.now().toUtc()) >
        const Duration(seconds: 20);
  }
}

class MediaPlaybackNotifier extends Notifier<MediaPlaybackState> {
  MediaPlaybackNotifier(this.gatewayId);
  final String gatewayId;

  int _generation = 0;

  @override
  MediaPlaybackState build() {
    ref.watch(sessionProvider.select((s) => (s.status, s.user?.userId)));
    _generation++;
    return MediaPlaybackState(generation: _generation);
  }

  void selectClip(MediaClip clip) {
    if (state.selectedClip?.mediaId == clip.mediaId) return;
    _generation++;
    state = MediaPlaybackState(selectedClip: clip, generation: _generation);
  }

  Future<PlaybackGrant?> requestGrant({bool forceRefresh = false}) async {
    final clip = state.selectedClip;
    if (clip == null || !ref.read(sessionProvider).isAuthenticated) return null;
    if (!forceRefresh && state.hasValidGrant) {
      return state.grant;
    }
    if (state.grantLoading) return null;

    final gen = _generation;
    final epoch = ref.read(sessionProvider.notifier).sessionEpoch;
    final userId = ref.read(currentUserProvider)?.userId;
    bool current() =>
        ref.mounted &&
        gen == _generation &&
        epoch == ref.read(sessionProvider.notifier).sessionEpoch &&
        userId == ref.read(currentUserProvider)?.userId &&
        ref.read(sessionProvider).isAuthenticated &&
        state.selectedClip?.mediaId == clip.mediaId;

    state = MediaPlaybackState(
      selectedClip: clip,
      grant: forceRefresh ? null : state.grant,
      grantLoading: true,
      generation: gen,
    );

    try {
      final grant = await ref
          .read(mediaRepositoryProvider)
          .grant(gatewayId, clip.mediaId);
      if (!current()) return null;
      state = MediaPlaybackState(
        selectedClip: clip,
        grant: grant,
        generation: gen,
      );
      return grant;
    } catch (error) {
      if (!current()) return null;
      if (error is ApiException && error.isNotFound) {
        state = MediaPlaybackState(grantError: error, generation: gen);
        unawaited(ref.read(mediaLibraryProvider(gatewayId).notifier).load());
      } else {
        state = MediaPlaybackState(
          selectedClip: clip,
          grantError: error,
          generation: gen,
        );
      }
      return null;
    }
  }
}

final mediaPlaybackProvider = NotifierProvider.autoDispose
    .family<MediaPlaybackNotifier, MediaPlaybackState, String>(
      MediaPlaybackNotifier.new,
    );
