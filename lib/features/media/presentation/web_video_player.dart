import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'web_video_player_stub.dart'
    if (dart.library.js_interop) 'web_video_player_web.dart'
    as impl;

abstract interface class VideoElementAdapter {
  Widget buildView();
  void setSource(String url);
  void clearSource();
  Future<bool> play();
  void pause();
  void seekTo(double seconds);

  set onLoadedMetadata(void Function(double durationSeconds)? handler);
  set onTimeUpdate(void Function(double currentTimeSeconds)? handler);
  set onWaiting(void Function(bool waiting)? handler);
  set onEnded(VoidCallback? handler);
  set onError(VoidCallback? handler);

  void dispose();
}

typedef VideoElementAdapterFactory = VideoElementAdapter Function();

final videoElementAdapterFactoryProvider = Provider<VideoElementAdapterFactory>(
  (_) => impl.createVideoElementAdapter,
);
