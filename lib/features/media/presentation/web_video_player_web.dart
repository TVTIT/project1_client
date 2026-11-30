import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'web_video_player.dart';

int _nextViewId = 0;

class _WebVideoElementAdapter implements VideoElementAdapter {
  _WebVideoElementAdapter()
    : _viewType = 'sanslab-video-${++_nextViewId}',
      _video = web.HTMLVideoElement() {
    _video
      ..controls = false
      ..preload = 'metadata'
      ..playsInline = true
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'contain'
      ..style.backgroundColor = 'black';

    _onMetadataJs = ((web.Event _) {
      if (_disposed) return;
      final dur = _video.duration;
      onLoadedMetadata?.call(dur.isFinite ? dur : 0);
    }).toJS;
    _onTimeUpdateJs = ((web.Event _) {
      if (_disposed) return;
      final cur = _video.currentTime;
      onTimeUpdate?.call(cur.isFinite ? cur : 0);
    }).toJS;
    _onWaitingJs = ((web.Event _) {
      if (_disposed) return;
      onWaiting?.call(true);
    }).toJS;
    _onPlayingJs = ((web.Event _) {
      if (_disposed) return;
      onWaiting?.call(false);
    }).toJS;
    _onCanPlayJs = ((web.Event _) {
      if (_disposed) return;
      onWaiting?.call(false);
    }).toJS;
    _onEndedJs = ((web.Event _) {
      if (_disposed) return;
      onEnded?.call();
    }).toJS;
    _onErrorJs = ((web.Event _) {
      if (_disposed) return;
      onError?.call();
    }).toJS;

    _video.addEventListener('loadedmetadata', _onMetadataJs);
    _video.addEventListener('timeupdate', _onTimeUpdateJs);
    _video.addEventListener('waiting', _onWaitingJs);
    _video.addEventListener('playing', _onPlayingJs);
    _video.addEventListener('canplay', _onCanPlayJs);
    _video.addEventListener('ended', _onEndedJs);
    _video.addEventListener('error', _onErrorJs);

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _video,
    );
  }

  final String _viewType;
  final web.HTMLVideoElement _video;
  bool _disposed = false;

  late final JSFunction _onMetadataJs;
  late final JSFunction _onTimeUpdateJs;
  late final JSFunction _onWaitingJs;
  late final JSFunction _onPlayingJs;
  late final JSFunction _onCanPlayJs;
  late final JSFunction _onEndedJs;
  late final JSFunction _onErrorJs;

  @override
  void Function(double durationSeconds)? onLoadedMetadata;

  @override
  void Function(double currentTimeSeconds)? onTimeUpdate;

  @override
  void Function(bool waiting)? onWaiting;

  @override
  VoidCallback? onEnded;

  @override
  VoidCallback? onError;

  @override
  Widget buildView() => HtmlElementView(viewType: _viewType);

  @override
  void setSource(String url) {
    if (_disposed) return;
    _video.src = url;
    _video.load();
  }

  @override
  void clearSource() {
    if (_disposed) return;
    _video.pause();
    _video.removeAttribute('src');
    _video.load();
  }

  @override
  Future<bool> play() async {
    if (_disposed) return false;
    try {
      await _video.play().toDart;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void pause() {
    if (_disposed) return;
    _video.pause();
  }

  @override
  void seekTo(double seconds) {
    if (_disposed) return;
    _video.currentTime = seconds;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _video.pause();
    _video.removeAttribute('src');
    _video.load();
    _video.removeEventListener('loadedmetadata', _onMetadataJs);
    _video.removeEventListener('timeupdate', _onTimeUpdateJs);
    _video.removeEventListener('waiting', _onWaitingJs);
    _video.removeEventListener('playing', _onPlayingJs);
    _video.removeEventListener('canplay', _onCanPlayJs);
    _video.removeEventListener('ended', _onEndedJs);
    _video.removeEventListener('error', _onErrorJs);
  }
}

VideoElementAdapter createVideoElementAdapter() => _WebVideoElementAdapter();
