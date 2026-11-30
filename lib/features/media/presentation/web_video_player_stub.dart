import 'package:flutter/widgets.dart';

import 'web_video_player.dart';

class _StubVideoElementAdapter implements VideoElementAdapter {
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
  Widget buildView() => const SizedBox.shrink();

  @override
  void setSource(String url) {}

  @override
  void clearSource() {}

  @override
  Future<bool> play() async => true;

  @override
  void pause() {}

  @override
  void seekTo(double seconds) {}

  @override
  void dispose() {}
}

VideoElementAdapter createVideoElementAdapter() => _StubVideoElementAdapter();
