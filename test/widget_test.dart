import 'dart:io';
import 'dart:math' as math;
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
  test('random signals stay in the window, keep their spacing and count, and are the same for the same day', () {
    for (final (count, from, to) in [(1, 10, 22), (4, 10, 22), (10, 10, 22), (10, 12, 14), (7, 0, 24)]) {
      final r = RandomSignals(count: count, from: from, to: to);
      for (var d = 1; d <= 30; d++) {
        final day = DateTime(2026, 12, d);
        final t = randomTimes(day, r);
        expect(t.length, count);
        expect(t.map((x) => x.toString()), randomTimes(day, r).map((x) => x.toString()), reason: 'stable');
        final gap = math.min(20, (to - from) * 60 ~/ count);
        for (var i = 0; i < t.length; i++) {
          expect(!t[i].isBefore(DateTime(2026, 12, d, from)) && t[i].isBefore(DateTime(2026, 12, d, to)), isTrue);
          if (i > 0) expect(t[i].difference(t[i - 1]).inMinutes, greaterThanOrEqualTo(gap));
        }
      }
    }
  });

  test('every ready sound is quiet, smooth (no click anywhere), ends in silence, and is a valid WAV', () {
    const p = Pattern(id: 'p', name: 'Rytm 1');
    for (final s in [
      ...presetSounds,
      const Sound(id: 'max', name: 'max', volume: 1, reverbMix: 1, reverbSize: 1, delayMix: 1, delayFeedback: .8),
    ]) {
      final r = render(s, p);
      final x = r.samples;
      var peak = 0.0, click = 0.0;
      for (var i = 2; i < x.length; i++) {
        peak = x[i].abs() > peak ? x[i].abs() : peak;
        final d2 = (x[i] - 2 * x[i - 1] + x[i - 2]).abs();
        click = d2 > click ? d2 : click;
      }
      expect(peak, lessThan(.96), reason: '${s.name}: never clipped');
      expect(peak, greaterThan(.05), reason: '${s.name}: audible');
      expect(click, lessThan(.06), reason: '${s.name}: a jump between samples is a click');
      expect(x.first.abs(), lessThan(1e-3));
      expect(x.last.abs(), lessThan(1e-3));
    }
    final w = wav(render(presetSounds.first).samples);
    expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
  });

  test('a sample and a trim: exact length, silent edges, no tail with the effects off', () {
    // a file that starts and ends mid-wave, at 44.1 kHz, through the real WAV reader
    final raw = Float32List.fromList([for (var i = 0; i < 44100 * 2; i++) .8 * (i % 100 < 50 ? 1 : -1) * (i % 7 / 7)]);
    final file = wav(raw);
    file.buffer.asByteData().setUint32(24, 44100, Endian.little);
    final x = loadSample(file);
    expect(x.length, closeTo(sampleRate * 2, 2));
    const bare = Sound(id: 's', name: 's', wave: Wave.sample, sample: 'x.wav', volume: 1);
    expect(render(bare, null, 240, x).seconds, closeTo(2.4, .01), reason: 'off: only the 0.4 s end pad');
    final cut = bare.copyWith(reverbOn: true, reverbMix: 1, reverbSize: 1, trimStart: .5, trimEnd: () => 1.5);
    final r = render(cut, const Pattern(id: 'p', name: 'p', gains: [1, 1], gap: 1), 240, x);
    expect(r.seconds, closeTo(1 + 1 + 1, .01), reason: 'two 1 s signals 1 s apart');
    expect(r.samples.first.abs(), lessThan(1e-3));
    expect(r.samples.last.abs(), lessThan(1e-3));
    expect(render(cut, null, 240, x).viewSeconds, greaterThan(2 + 4), reason: 'the editor sees the whole reverb tail');
  });

  test('the equalizer does what its curve says: a band at 1 kHz −12 dB makes a 1 kHz tone 12 dB quieter', () {
    const tone = Sound(id: 't', name: 't', freq: 1000, length: 4, volume: 1);
    double rms(Sound s) {
      final x = render(s).samples;
      var e = 0.0;
      for (var i = x.length ~/ 3; i < x.length ~/ 2; i++) {
        e += x[i] * x[i];
      }
      return e;
    }

    final cut = tone.copyWith(eqOn: true, eq: const [Band(1000, -12)]);
    final db = 10 * math.log(rms(cut) / rms(tone)) / math.ln10;
    expect(db, closeTo(-12, .5));
    expect(responseDb(cut.bands, 1000), closeTo(-12, .01));
    expect(
      responseDb(const [Band(1000, -12, 6)], 2000),
      greaterThan(responseDb(const [Band(1000, -12, .5)], 2000) + 6),
      reason: 'a narrow band leaves an octave away almost untouched',
    );
    expect(rms(tone.copyWith(eq: const [Band(1000, -12)])), rms(tone), reason: 'switched off: no change');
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
    // a timer that has rung with its echo is deleted; weekly and one-time clock alarms are kept
    final later = now.add(const Duration(minutes: 221));
    expect(delay.spent(now, p), isFalse);
    expect(delay.spent(later, p), isTrue);
    expect(delay.copyWith(enabled: false).spent(later, p), isTrue, reason: 'switched off, but its time passed');
    expect(weekly.spent(later, p), isFalse);
    expect(const Alarm(id: 'c', hour: 6, soundId: 's', patternId: 'p').armed(now).spent(later, p), isFalse);
  });

  testWidgets('home and the sound lab fit a small phone without overflow', (tester) async {
    final dir = Directory.systemTemp.createTempSync('wakeup_test');
    final store = Store(dir.path, native: false);
    await tester.runAsync(store.load);
    store.putAlarm(
      const Alarm(
        id: 'a',
        hour: 6,
        minute: 30,
        days: {1, 2, 3, 4, 5},
        soundId: 'pre-swit',
        patternId: 'p1',
      ).armed(DateTime.now()),
    );
    store.putSound(presetSounds.first.copyWith(id: 'eq', eqOn: true, eq: const [Band(250, -3), Band(4000, 4)]));
    for (final size in const [Size(360, 740), Size(412, 915)]) {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      await tester.pumpWidget(WakeUpApp(store: store));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.longPress(find.text('06:30').last);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Wyłączone'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: 'selection bar at $size');
      await tester.tap(find.byTooltip('Anuluj'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Nowy budzik'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Za'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('4 h'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final screen in [
        SoundLab(store: store),
        SoundEditor(store: store, id: 'pre-swit'),
        SoundEditor(store: store, id: 'eq'),
        EqScreen(
          store: store,
          id: 'eq',
          render: ValueNotifier(null),
          position: ValueNotifier(null),
          onPut: store.putSound,
        ),
        PatternEditor(store: store, id: 'p1'),
      ]) {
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
