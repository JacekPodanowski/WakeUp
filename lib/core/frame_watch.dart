import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Self-reporting smoothness: in debug and profile builds, logs one line per burst of slow frames
/// (`[frames] 3/120 over 16 ms, worst 31 ms (build 4, raster 27)`). Read with `adb logcat -s flutter`.
/// Build-heavy = too much rebuilt; raster-heavy = expensive paint (blur, saveLayer, big repaint area).
class FrameWatch {
  static const budgetMs = 16.7;

  static void install() {
    if (kReleaseMode) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    var slow = 0;
    FrameTiming? worst;
    for (final t in timings) {
      if (t.totalSpan.inMicroseconds / 1000 > budgetMs) {
        slow++;
        if (worst == null || t.totalSpan > worst.totalSpan) worst = t;
      }
    }
    if (worst == null) return;
    String ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(0);
    debugPrint(
      '[frames] $slow/${timings.length} over ${budgetMs.round()} ms, worst ${ms(worst.totalSpan)} ms '
      '(build ${ms(worst.buildDuration)}, raster ${ms(worst.rasterDuration)})',
    );
  }
}
