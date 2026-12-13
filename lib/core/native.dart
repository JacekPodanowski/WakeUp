import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The one bridge to Android (`MainActivity.kt`): app folder, the alarm schedule, playback, alarm volume.
class Native {
  static const _ch = MethodChannel('wakeup');

  /// Fires when a playback (preview or alarm) ends.
  static final playing = ValueNotifier<bool>(false);

  /// An alarm is sounding (a preview is not): the home screen shows it with a stop button.
  static final ringing = ValueNotifier<bool>(false);

  static void init() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'playing') {
        final m = (call.arguments as Map).cast<String, Object?>();
        playing.value = m['playing'] == true;
        ringing.value = m['ringing'] == true;
      }
    });
  }

  static Future<String> filesDir() async => (await _ch.invokeMethod<String>('filesDir'))!;

  /// The system file picker for an audio file, decoded to a mono WAV at [dest]; its name, or null when cancelled.
  static Future<String?> pickSample(String dest) => _ch.invokeMethod<String>('pickSample', {'dest': dest});

  /// Decodes any audio file on disk ([src]) to a mono WAV at [dest].
  static Future<void> decodeFile(String src, String dest) => _ch.invokeMethod('decodeFile', {'src': src, 'dest': dest});

  /// Re-reads `schedule.json` and sets the next system alarm clock.
  static Future<void> reschedule() => _ch.invokeMethod('reschedule');

  static Future<void> play(String path, {double gain = 1, bool loop = false, int startMs = 0}) async {
    playing.value = true;
    await _ch.invokeMethod('play', {'path': path, 'gain': gain, 'loop': loop, 'startMs': startMs});
  }

  static Future<void> stop() async {
    playing.value = false;
    ringing.value = false;
    await _ch.invokeMethod('stop');
  }

  /// Health of the ringing path: alarm stream volume, the exact-alarm permission, and whether the ring screen can open
  /// over the lock screen (false only on MIUI without its own two permissions, `LockScreen.kt`).
  static Future<({int volume, int max, bool exact, bool lockScreen, bool playing})> status() async {
    final m = (await _ch.invokeMapMethod<String, Object?>('status'))!;
    playing.value = m['playing'] == true;
    ringing.value = m['ringing'] == true;
    return (
      volume: m['volume'] as int,
      max: m['max'] as int,
      exact: m['exact'] == true,
      lockScreen: m['lockScreen'] != false,
      playing: m['playing'] == true,
    );
  }

  /// Opens MIUI's permission page for the app (the app's settings elsewhere).
  static Future<void> openLockScreenSettings() => _ch.invokeMethod('openLockScreenSettings');

  /// Shows the system alarm volume slider.
  static Future<void> showAlarmVolume() => _ch.invokeMethod('showAlarmVolume');

  /// Opens the system page that grants exact alarms (Android 12+ when it was revoked).
  static Future<void> openExactAlarmSettings() => _ch.invokeMethod('openExactAlarmSettings');
}
