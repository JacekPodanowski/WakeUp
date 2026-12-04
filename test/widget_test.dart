import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake_up/core/format.dart';
import 'package:wake_up/core/model.dart';
import 'package:wake_up/core/store.dart';
import 'package:wake_up/core/synth.dart';
import 'package:wake_up/main.dart';
import 'package:wake_up/screens/sound_lab.dart';

void main() {
  test('the default alarm sound is quiet, starts and ends in silence, and is a valid WAV', () {
    const s = Sound(id: 's', name: 'Dźwięk 1');
    const p = Pattern(id: 'p', name: 'Rytm 1');
    final r = render(s, p);
    var peak = 0.0;
    for (final v in r.samples) {
      peak = v.abs() > peak ? v.abs() : peak;
    }
    expect(peak, lessThan(.6), reason: 'subtle: never near full scale');
    expect(peak, greaterThan(.05), reason: 'but audible');
    expect(r.samples.first.abs(), lessThan(1e-3));
    expect(r.samples.last.abs(), lessThan(.01));
    final w = wav(r.samples);
    expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
    expect(ByteData.sublistView(w).getUint32(40, Endian.little), r.samples.length * 2);
  });

  test('weekly and one-time alarms ring at the right moment, echoes follow', () {
    final now = DateTime(2026, 12, 4, 23, 0); // a Friday
    const p = Pattern(id: 'p', name: 'x', gains: [.2], echoes: [Echo(15, .8)]);
    final weekly = const Alarm(id: 'a', hour: 6, minute: 0, days: {1}, soundId: 's', patternId: 'p').armed(now);
    expect(weekly.nextRing(now), DateTime(2026, 12, 7, 6, 0));
    final delay = const Alarm(id: 'b', afterMinutes: 205, soundId: 's', patternId: 'p').armed(now);
    expect(inWords(delay.nextRing(now)!.difference(now)), 'za 3 godz. 25 min');
    final ev = eventsFor(delay, p, 'x.wav', now);
    expect(ev.map((e) => e.at - now.millisecondsSinceEpoch), [205 * 60000, 220 * 60000]);
    expect(ev.last.gain, .8);
  });

  testWidgets('home and the sound lab fit a small phone without overflow', (tester) async {
    final dir = Directory.systemTemp.createTempSync('wakeup_test');
    final store = Store(dir.path, native: false);
    await tester.runAsync(store.load);
    store.putAlarm(
      const Alarm(id: 'a', hour: 6, minute: 30, days: {1, 2, 3, 4, 5}, soundId: 's1', patternId: 'p1').armed(DateTime.now()),
    );
    for (final size in const [Size(360, 740), Size(412, 915)]) {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      await tester.pumpWidget(WakeUpApp(store: store));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Nowy budzik'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Za'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('4 h'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final screen in [SoundLab(store: store), SoundEditor(store: store, id: 's1'), PatternEditor(store: store, id: 'p1')]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType} at $size');
      }
      expect(tester.takeException(), isNull);
    }
    await tester.runAsync(store.flush);
    tester.view.reset();
  });
}
