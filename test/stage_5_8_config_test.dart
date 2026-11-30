import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/config/app_config.dart';

void main() {
  final base = <String, String>{
    'BACKEND_API_BASE_URL': 'http://localhost/v1/',
    'SUPABASE_URL': 'http://localhost',
    'SUPABASE_ANON_KEY': 'sb_publishable_test',
    'ENVIRONMENT': 'development',
  };

  test('optional capabilities are disabled for existing configurations', () {
    final config = AppConfig.parse(base);
    expect(config.sensorControlEnabled, isFalse);
    expect(config.commandCancelEnabled, isFalse);
    expect(config.videoPlaybackOrigin, isNull);
  });

  test('explicit capabilities are parsed', () {
    final config = AppConfig.parse({
      ...base,
      'CLIENT_SENSOR_CONTROL_ENABLED': 'true',
      'CLIENT_COMMAND_CANCEL_ENABLED': 'true',
      'CLIENT_VIDEO_PLAYBACK_ORIGIN': 'https://video.example.com',
    });
    expect(config.sensorControlEnabled, isTrue);
    expect(config.commandCancelEnabled, isTrue);
    expect(config.videoPlaybackOrigin, 'https://video.example.com');
  });

  test('rejects invalid flags and unsafe playback origins', () {
    for (final fields in [
      {'CLIENT_SENSOR_CONTROL_ENABLED': 'yes'},
      {'CLIENT_COMMAND_CANCEL_ENABLED': 'true'},
      {'CLIENT_VIDEO_PLAYBACK_ORIGIN': 'http://video.example.com'},
      {'CLIENT_VIDEO_PLAYBACK_ORIGIN': 'https://video.example.com/path'},
      {'CLIENT_VIDEO_PLAYBACK_ORIGIN': 'https://user@video.example.com'},
      {'CLIENT_VIDEO_PLAYBACK_ORIGIN': 'https://video.example.com/?x=1'},
    ]) {
      expect(
        () => AppConfig.parse({...base, ...fields}),
        throwsFormatException,
      );
    }
  });
}
