import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/session.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/routes.dart';
import '../../../core/utils/date_time_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/states.dart';
import '../../gateways/data/gateway_dto.dart';
import '../data/media_repository.dart';
import '../providers/media_library_provider.dart';
import 'web_video_player.dart';

class GatewayVideosScreen extends ConsumerStatefulWidget {
  const GatewayVideosScreen({super.key, required this.gatewayId});
  final String gatewayId;

  @override
  ConsumerState<GatewayVideosScreen> createState() =>
      _GatewayVideosScreenState();
}

class _GatewayVideosScreenState extends ConsumerState<GatewayVideosScreen> {
  late final VideoElementAdapter _adapter;
  int _activeGeneration = 0;

  bool _hasMetadata = false;
  bool _isPlaying = false;
  bool _buffering = false;
  bool _playbackError = false;
  bool _recoveredThisIncident = false;
  double _durationSeconds = 0;
  double _positionSeconds = 0;
  double? _pendingSeekSeconds;
  bool _pendingPlay = false;

  @override
  void initState() {
    super.initState();
    _adapter = ref.read(videoElementAdapterFactoryProvider)();
    _bindAdapterCallbacks();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(mediaLibraryProvider(widget.gatewayId).notifier).load();
      }
    });
  }

  @override
  void didUpdateWidget(covariant GatewayVideosScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gatewayId != widget.gatewayId) {
      _resetPlayer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(mediaLibraryProvider(widget.gatewayId).notifier).load();
        }
      });
    }
  }

  @override
  void dispose() {
    _adapter.dispose();
    super.dispose();
  }

  void _bindAdapterCallbacks() {
    _adapter.onLoadedMetadata = (duration) {
      if (!mounted) return;
      final gen = ref.read(mediaPlaybackProvider(widget.gatewayId)).generation;
      if (gen != _activeGeneration) return;
      setState(() {
        _hasMetadata = true;
        _durationSeconds = duration;
        _buffering = false;
        _playbackError = false;
      });
      final seek = _pendingSeekSeconds;
      _pendingSeekSeconds = null;
      if (seek != null && duration > 0) {
        final clamped = seek.clamp(0.0, duration);
        _adapter.seekTo(clamped);
        setState(() => _positionSeconds = clamped);
      }
      final shouldPlay = _pendingPlay;
      _pendingPlay = false;
      if (shouldPlay) {
        unawaited(_startPlayWithActivationCheck(gen));
      }
    };
    _adapter.onTimeUpdate = (pos) {
      if (!mounted) return;
      final gen = ref.read(mediaPlaybackProvider(widget.gatewayId)).generation;
      if (gen != _activeGeneration) return;
      setState(() => _positionSeconds = pos);
    };
    _adapter.onWaiting = (waiting) {
      if (!mounted) return;
      final gen = ref.read(mediaPlaybackProvider(widget.gatewayId)).generation;
      if (gen != _activeGeneration) return;
      setState(() => _buffering = waiting);
    };
    _adapter.onEnded = () {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _buffering = false;
      });
    };
    _adapter.onError = () {
      if (!mounted) return;
      final playback = ref.read(mediaPlaybackProvider(widget.gatewayId));
      if (playback.generation != _activeGeneration ||
          playback.selectedClip == null) {
        return;
      }
      if (!_recoveredThisIncident) {
        _recoveredThisIncident = true;
        unawaited(
          _requestAndLoad(
            forceRefresh: true,
            preservePosition: _positionSeconds,
            preservePlay: _isPlaying,
          ),
        );
      } else {
        setState(() {
          _isPlaying = false;
          _buffering = false;
          _playbackError = true;
        });
      }
    };
  }

  void _resetPlayer() {
    _adapter.clearSource();
    _activeGeneration = ref
        .read(mediaPlaybackProvider(widget.gatewayId))
        .generation;
    setState(() {
      _hasMetadata = false;
      _isPlaying = false;
      _buffering = false;
      _playbackError = false;
      _recoveredThisIncident = false;
      _durationSeconds = 0;
      _positionSeconds = 0;
      _pendingSeekSeconds = null;
      _pendingPlay = false;
    });
  }

  Future<void> _startPlayWithActivationCheck(int gen) async {
    final ok = await _adapter.play();
    if (!mounted ||
        ref.read(mediaPlaybackProvider(widget.gatewayId)).generation != gen) {
      return;
    }
    setState(() {
      _isPlaying = ok;
      if (ok) _recoveredThisIncident = false;
    });
  }

  Future<void> _requestAndLoad({
    required bool forceRefresh,
    double? preservePosition,
    bool preservePlay = true,
  }) async {
    final notifier = ref.read(mediaPlaybackProvider(widget.gatewayId).notifier);
    final beforeState = ref.read(mediaPlaybackProvider(widget.gatewayId));
    if (beforeState.selectedClip == null) return;
    final gen = beforeState.generation;
    _activeGeneration = gen;

    setState(() {
      _buffering = true;
      _playbackError = false;
    });

    final grant = await notifier.requestGrant(forceRefresh: forceRefresh);
    if (!mounted) return;
    final afterState = ref.read(mediaPlaybackProvider(widget.gatewayId));
    if (afterState.generation != gen || grant == null) {
      setState(() => _buffering = false);
      return;
    }

    _pendingSeekSeconds = preservePosition;
    _pendingPlay = preservePlay;
    _hasMetadata = false;
    _adapter.setSource(grant.url.toString());
  }

  Future<void> _onPlayPausePressed() async {
    final playback = ref.read(mediaPlaybackProvider(widget.gatewayId));
    if (playback.selectedClip == null) return;

    if (_isPlaying) {
      _adapter.pause();
      setState(() => _isPlaying = false);
      return;
    }

    if (playback.hasValidGrant && _hasMetadata) {
      await _startPlayWithActivationCheck(playback.generation);
      return;
    }

    _recoveredThisIncident = false;
    await _requestAndLoad(
      forceRefresh: !playback.hasValidGrant,
      preservePosition: _positionSeconds > 0 ? _positionSeconds : null,
      preservePlay: true,
    );
  }

  Future<void> _onSeek(double seconds) async {
    final playback = ref.read(mediaPlaybackProvider(widget.gatewayId));
    if (playback.selectedClip == null || !_hasMetadata) return;
    if (!playback.hasValidGrant) {
      _recoveredThisIncident = false;
      await _requestAndLoad(
        forceRefresh: true,
        preservePosition: seconds,
        preservePlay: _isPlaying,
      );
      return;
    }
    _adapter.seekTo(seconds);
    setState(() => _positionSeconds = seconds);
  }

  String _formatDuration(double seconds) {
    final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
    final mins = (total ~/ 60).toString().padLeft(2, '0');
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _formatSize(BigInt bytes) {
    final b = bytes.toDouble();
    if (b < 1024) return '$bytes B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1024 * 1024 * 1024) {
      return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => (s.status, s.user?.userId)), (
      _,
      _,
    ) {
      _resetPlayer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(sessionProvider).isAuthenticated) {
          ref.read(mediaLibraryProvider(widget.gatewayId).notifier).load();
        }
      });
    });

    final l = L.of(context);
    final t = KiteText.of(context);
    final c = KiteColors.of(context);
    final library = ref.watch(mediaLibraryProvider(widget.gatewayId));
    final playback = ref.watch(mediaPlaybackProvider(widget.gatewayId));
    final origin = AppConfig.currentOrNull?.videoPlaybackOrigin;
    final isDesktop =
        !KiteBreak.isMobile(context) && !KiteBreak.isTablet(context);

    final playerPane = _buildPlayerPane(l, t, c, playback);
    final listPane = _buildListPane(l, t, c, library, playback);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(KiteSpace.xl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      context.go(R.gatewayDetail(widget.gatewayId)),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(l.videoBackToGateway),
                ),
              ),
              const SizedBox(height: KiteSpace.md),
              Text(l.videoLibraryTitle, style: t.h3),
              const SizedBox(height: KiteSpace.xs),
              SelectableText(
                widget.gatewayId,
                style: t.muted.copyWith(fontFamily: 'monospace'),
              ),
              const SizedBox(height: KiteSpace.xl),
              if (origin == null || origin.isEmpty || library.unavailable)
                KiteCard(
                  title: l.videoLibraryTitle,
                  child: Text(l.videoUnavailable),
                )
              else if (!isValidGatewayId(widget.gatewayId) || library.denied)
                KiteCard(
                  title: l.videoLibraryTitle,
                  child: Text(l.twinNotFound),
                )
              else if (isDesktop)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: playerPane),
                    const SizedBox(width: KiteSpace.lg),
                    Expanded(flex: 2, child: listPane),
                  ],
                )
              else ...[
                playerPane,
                const SizedBox(height: KiteSpace.lg),
                listPane,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerPane(
    L l,
    KiteText t,
    KiteColors c,
    MediaPlaybackState playback,
  ) {
    final clip = playback.selectedClip;
    return KiteCard(
      title: clip?.fileName ?? l.videoLibraryTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.black,
                borderRadius: KiteRadius.allMd,
              ),
              clipBehavior: Clip.antiAlias,
              child: clip == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(KiteSpace.lg),
                        child: Text(
                          l.videoSelectPrompt,
                          style: t.small.copyWith(color: Colors.white70),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : _adapter.buildView(),
            ),
          ),
          if (clip != null) ...[
            const SizedBox(height: KiteSpace.md),
            if (playback.grantLoading || _buffering)
              const LinearProgressIndicator(),
            if (playback.grantError != null) ...[
              const SizedBox(height: KiteSpace.sm),
              Text(
                playback.grantError is ApiException &&
                        (playback.grantError as ApiException).requestId != null
                    ? '${l.videoGrantError} (Request ID: ${(playback.grantError as ApiException).requestId})'
                    : l.videoGrantError,
                style: t.small.copyWith(color: c.destructive),
              ),
            ],
            if (_playbackError) ...[
              const SizedBox(height: KiteSpace.sm),
              Text(
                l.videoPlaybackError,
                style: t.small.copyWith(color: c.destructive),
              ),
            ],
            const SizedBox(height: KiteSpace.sm),
            Wrap(
              spacing: KiteSpace.md,
              runSpacing: KiteSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KiteButton(
                  key: const ValueKey('video-play-pause-btn'),
                  onPressed: playback.grantLoading ? null : _onPlayPausePressed,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isPlaying ? Icons.pause : Icons.play_arrow,
                        size: 18,
                      ),
                      const SizedBox(width: KiteSpace.xs),
                      Text(_isPlaying ? l.videoPauseButton : l.videoPlayButton),
                    ],
                  ),
                ),
                Text(
                  _hasMetadata
                      ? '${_formatDuration(_positionSeconds)} / ${_formatDuration(_durationSeconds)}'
                      : (playback.grant != null
                            ? l.videoLoadingMetadata
                            : '00:00 / 00:00'),
                  style: t.small.copyWith(fontFamily: 'monospace'),
                ),
              ],
            ),
            Slider(
              key: const ValueKey('video-seek-slider'),
              value: _hasMetadata && _durationSeconds > 0
                  ? _positionSeconds.clamp(0.0, _durationSeconds)
                  : 0.0,
              max: _hasMetadata && _durationSeconds > 0
                  ? _durationSeconds
                  : 1.0,
              onChanged: _hasMetadata && _durationSeconds > 0
                  ? (val) => _onSeek(val)
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListPane(
    L l,
    KiteText t,
    KiteColors c,
    MediaLibraryState library,
    MediaPlaybackState playback,
  ) {
    return KiteCard(
      title: l.videoLibraryTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (library.loading && library.items.isEmpty) const LoadingState(),
          if (library.error != null) ...[
            Text(l.videoLoadError),
            if (library.error case ApiException(:final requestId?))
              Text('Request ID: $requestId'),
            TextButton(
              onPressed: () => ref
                  .read(mediaLibraryProvider(widget.gatewayId).notifier)
                  .load(),
              child: Text(l.actionRetry),
            ),
          ],
          if (!library.loading &&
              library.error == null &&
              library.items.isEmpty)
            Text(l.videoEmpty),
          for (final clip in library.items)
            _buildClipTile(l, t, c, clip, playback),
          if (library.nextCursor != null && !library.loading) ...[
            const SizedBox(height: KiteSpace.sm),
            KiteButton.outline(
              key: const ValueKey('video-load-more-btn'),
              onPressed: () => ref
                  .read(mediaLibraryProvider(widget.gatewayId).notifier)
                  .loadMore(),
              child: Text(l.videoLoadMore),
            ),
          ],
          if (library.loading && library.items.isNotEmpty)
            const LinearProgressIndicator(),
        ],
      ),
    );
  }

  Widget _buildClipTile(
    L l,
    KiteText t,
    KiteColors c,
    MediaClip clip,
    MediaPlaybackState playback,
  ) {
    final selected = playback.selectedClip?.mediaId == clip.mediaId;
    return InkWell(
      key: ValueKey('video-clip-${clip.mediaId}'),
      onTap: () {
        ref
            .read(mediaPlaybackProvider(widget.gatewayId).notifier)
            .selectClip(clip);
        _resetPlayer();
      },
      borderRadius: KiteRadius.allMd,
      child: Container(
        margin: const EdgeInsets.only(bottom: KiteSpace.sm),
        padding: const EdgeInsets.all(KiteSpace.md),
        decoration: BoxDecoration(
          color: selected ? c.muted : c.card,
          border: Border.all(color: selected ? c.primary : c.border),
          borderRadius: KiteRadius.allMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l.videoCapturedAt}: ${formatLocalDateTime(clip.capturedAt)}',
              style: t.small.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: KiteSpace.xs),
            Text(
              '${l.videoSizeBytes}: ${_formatSize(clip.sizeBytes)}',
              style: t.small,
            ),
            Text(
              '${l.videoReadyAt}: ${formatLocalDateTime(clip.readyAt)}',
              style: t.muted.copyWith(fontSize: 12),
            ),
            Text(
              clip.fileName,
              style: t.muted.copyWith(fontFamily: 'monospace', fontSize: 11),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
