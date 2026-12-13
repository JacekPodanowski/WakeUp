import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'native.dart';
import 'synth.dart' as synth;

/// The whole app state in one place, saved to `wakeup.json`: the user's sound presets, rhythm presets and
/// alarms. Every change ends in [_sync]: save, render what armed alarms need, write `schedule.json`, ask Android
/// to set the next alarm. One path, self-healing.
class Store extends ChangeNotifier {
  Store(this.dir, {this.native = true});

  final String dir;
  final bool native; // false in tests: no platform channel, no isolates

  List<Sound> sounds = [...presetSounds];
  List<Pattern> patterns = [...presetPatterns, const Pattern(id: 'p1', name: 'Rytm 1')];
  // the first sound and the first rhythm are the defaults (★ in the library)
  List<Alarm> alarms = [];
  RandomSignals randoms = const RandomSignals();
  bool guideSeen = false;
  bool soothingAdded = false; // the downloaded track joined the library (once; a user who deletes it keeps it deleted)
  DateTime _synced = DateTime.now(); // the day random signals were last written for

  /// The ringing path is broken (a render or schedule failed); shown on the home screen.
  final problem = ValueNotifier<String?>(null);

  File get _file => File('$dir/wakeup.json');
  Directory get _renders => Directory('$dir/render');
  Directory get _samples => Directory('$dir/samples');
  final _sampleCache = <String, Float32List>{};

  static String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<void> load() async {
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, Object?>;
      final v = j['version'];
      if (v == 3 || v == 4 || v == 5 || v == 6) {
        var s = [for (final x in j['sounds'] as List? ?? const []) Sound.fromJson((x as Map).cast())];
        if (v == 3) s = [...s, ...presetSounds.where((p) => !s.any((x) => x.id == p.id))]; // the ready sounds, once
        final p = [for (final x in j['patterns'] as List? ?? const []) Pattern.fromJson((x as Map).cast())];
        if (s.isNotEmpty) sounds = s;
        if (p.isNotEmpty) patterns = p;
        // the ready rhythms, once: in front, so "Normalny" is the base rhythm
        if (v == 3 || v == 4) patterns = [...presetPatterns.where((x) => !patterns.any((y) => y.id == x.id)), ...patterns];
      } // older files held our sample presets: the library starts fresh, the alarms stay
      if (j['random'] is Map) randoms = RandomSignals.fromJson((j['random'] as Map).cast());
      guideSeen = j['guideSeen'] == true;
      soothingAdded = j['soothing'] == true;
      alarms = [for (final a in j['alarms'] as List? ?? const []) Alarm.fromJson((a as Map).cast())];
    } on PathNotFoundException {
      // first start: one base sound, one base rhythm, no alarms
    } catch (e) {
      debugPrint('[store] wakeup.json unreadable, starting from defaults: $e');
    }
    _settle();
    notifyListeners();
    await _sync();
  }

  /// Spent timers are deleted, one-time alarms whose last ring has passed are switched off (weekly ones stay);
  /// a deleted preset falls back to the first.
  void _settle() {
    final now = DateTime.now();
    alarms = [
      for (final a in alarms.where((a) => !a.spent(now, patternOf(a))))
        () {
          var x = a;
          if (!sounds.any((s) => s.id == x.soundId)) x = x.copyWith(soundId: sounds.first.id);
          if (!patterns.any((p) => p.id == x.patternId)) x = x.copyWith(patternId: patterns.first.id);
          if (x.enabled && !x.isWeekly && !x.alive(now, patternOf(x))) x = x.copyWith(enabled: false);
          return x;
        }(),
    ];
  }

  /// A random signal is the default rhythm without its echoes.
  Pattern get _single => Pattern(id: 'random', name: 'random', gains: patterns.first.gains, gap: patterns.first.gap);

  Sound soundOf(Alarm a) => sound(a.soundId);
  Pattern patternOf(Alarm a) => pattern(a.patternId);
  Sound sound(String id) => sounds.firstWhere((s) => s.id == id, orElse: () => sounds.first);
  Pattern pattern(String id) => patterns.firstWhere((p) => p.id == id, orElse: () => patterns.first);

  /// The alarm that rings next and when, or null.
  (Alarm, DateTime)? next([DateTime? at]) {
    final now = at ?? DateTime.now();
    (Alarm, DateTime)? best;
    for (final a in alarms) {
      final t = a.nextRing(now);
      if (t != null && (best == null || t.isBefore(best.$2))) best = (a, t);
    }
    return best;
  }

  // ---- changes ----

  void putAlarm(Alarm a) => _put(alarms, a, (x) => x.id, (l) => alarms = l);
  void putSound(Sound s) => _put(sounds, s, (x) => x.id, (l) => sounds = l);
  void putPattern(Pattern p) => _put(patterns, p, (x) => x.id, (l) => patterns = l);

  /// The default preset is simply the first: new alarms and every fallback take it.
  void makeDefaultSound(String id) => _change(() => sounds = _front(sounds, (s) => s.id == id));
  void makeDefaultPattern(String id) => _change(() => patterns = _front(patterns, (p) => p.id == id));
  static List<X> _front<X>(List<X> l, bool Function(X) hit) => [...l.where(hit), ...l.where((x) => !hit(x))];

  void setRandoms(RandomSignals r) => _change(() => randoms = r);
  void markGuideSeen() => _change(() => guideSeen = true);

  void removeAlarm(String id) => _change(() => alarms = alarms.where((a) => a.id != id).toList());

  /// The last preset of a kind stays: an alarm always has something to play.
  void removeSound(String id) {
    if (sounds.length > 1) _change(() => sounds = sounds.where((s) => s.id != id).toList());
  }

  void removePattern(String id) {
    if (patterns.length > 1) _change(() => patterns = patterns.where((p) => p.id != id).toList());
  }

  /// On every minute and when the app comes back: what has rung meanwhile is tidied away, on screen too.
  void tidy() {
    final before = jsonEncode([for (final a in alarms) a.toJson()]);
    _settle();
    final today = DateTime.now();
    final newDay = randoms.on && today.day != _synced.day; // tomorrow's random times join the schedule
    if (newDay || jsonEncode([for (final a in alarms) a.toJson()]) != before) _change(() {});
  }

  void toggle(Alarm a) => putAlarm(a.enabled ? a.copyWith(enabled: false) : a.armed(DateTime.now()));

  /// "Dźwięk 2", "Rytm 3": the first free number.
  static String freeName(String base, Iterable<String> taken) {
    for (var i = 1; ; i++) {
      if (!taken.contains('$base $i')) return '$base $i';
    }
  }

  void _put<X>(List<X> list, X item, String Function(X) id, void Function(List<X>) set) => _change(() {
    final i = list.indexWhere((x) => id(x) == id(item));
    set(i < 0 ? [...list, item] : ([...list]..[i] = item));
  });

  Timer? _debounce;
  void _change(void Function() f) {
    f();
    _settle();
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _sync);
  }

  /// Settle any pending change now (the app is leaving the screen).
  Future<void> flush() async {
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      await _sync();
    }
  }

  // ---- the one path to disk and to Android ----

  Future<void>? _running;
  bool _again = false;

  Future<void> _sync() async {
    if (_running != null) {
      _again = true;
      return _running;
    }
    _running = _syncOnce();
    try {
      await _running;
    } finally {
      _running = null;
    }
    if (_again) {
      _again = false;
      await _sync();
    }
  }

  Future<void> _syncOnce() async {
    try {
      final json = jsonEncode({
        'version': 6,
        'sounds': [for (final s in sounds) s.toJson()],
        'patterns': [for (final p in patterns) p.toJson()],
        'alarms': [for (final a in alarms) a.toJson()],
        'random': randoms.toJson(),
        'guideSeen': guideSeen,
        'soothing': soothingAdded,
      });
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(_file.path);

      await _renders.create(recursive: true);
      final now = DateTime.now();
      final events = <RingEvent>[];
      final keep = <String>{};
      for (final a in alarms.where((a) => a.enabled)) {
        final s = soundOf(a), p = patternOf(a);
        final path = '${_renders.path}/${_hash('${synth.engine}${s.audioKey}${p.audioKey}')}.wav';
        keep.add(path);
        if (!File(path).existsSync()) await renderTo(path, s, p);
        events.addAll(eventsFor(a, p, path, now));
      }
      if (randoms.on) {
        final path = '${_renders.path}/${_hash('${synth.engine}${sounds.first.audioKey}${_single.audioKey}')}.wav';
        keep.add(path);
        if (!File(path).existsSync()) await renderTo(path, sounds.first, _single);
        events.addAll(randomEvents(randoms, path, now));
      }
      _synced = now;
      for (final f in _renders.listSync().whereType<File>()) {
        if (!keep.contains(f.path)) f.deleteSync();
      }
      // a sample no sound uses any more (deleted, replaced) leaves with it
      final used = {for (final s in sounds) ?s.sample};
      if (_samples.existsSync()) {
        for (final f in _samples.listSync().whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (!used.contains(name) && !name.endsWith('.tmp')) {
            f.deleteSync();
            _sampleCache.remove(name);
          }
        }
      }
      final sched = File('$dir/schedule.json.tmp');
      await sched.writeAsString(jsonEncode([for (final e in events) e.toJson()]), flush: true);
      await sched.rename('$dir/schedule.json');
      if (native) await Native.reschedule();
      problem.value = null;
    } catch (e, st) {
      debugPrint('[store] sync failed: $e\n$st');
      problem.value = 'Nie udało się ustawić budzika: $e';
    }
  }

  /// Heavy work (synthesis) runs off the UI isolate; tests run it in place (no isolates under fake time).
  Future<R> offThread<R>(R Function() f) => native ? Isolate.run(f) : Future.value(f());

  /// The sound's sample at the synth's rate, read once; null for a synth voice or a missing file (the synth then
  /// plays a sine, so an alarm always rings).
  Future<Float32List?> sampleOf(Sound s) async {
    final name = s.sample;
    if (s.wave != Wave.sample || name == null) return null;
    final hit = _sampleCache[name];
    if (hit != null) return hit;
    try {
      final bytes = await File('${_samples.path}/$name').readAsBytes();
      return _sampleCache[name] = await offThread(() => synth.loadSample(bytes));
    } catch (e) {
      debugPrint('[store] sample $name unreadable, a sine plays instead: $e');
      return null;
    }
  }

  /// First launch: downloads the soothing track once (opus, decoded to a WAV by Android) and makes it the default
  /// sound. Offline or failed: nothing changes, the synth signal keeps ringing, and the next launch tries again.
  Future<void> fetchSoothing() async {
    if (soothingAdded || !native) return;
    try {
      await _samples.create(recursive: true);
      final wav = File('${_samples.path}/$soothingSample');
      if (!wav.existsSync()) {
        final opus = File('${_samples.path}/soothing-3.opus.tmp');
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
        try {
          final res = await (await client.getUrl(Uri.parse(soothingUrl))).close().timeout(const Duration(seconds: 60));
          if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(soothingUrl));
          final sink = opus.openWrite();
          await res.pipe(sink).timeout(const Duration(minutes: 3));
        } finally {
          client.close(force: true);
        }
        final tmpWav = '${wav.path}.tmp';
        await Native.decodeFile(opus.path, tmpWav);
        await File(tmpWav).rename(wav.path);
        await opus.delete();
      }
      if (sounds.any((s) => s.id == soothingSound.id)) return;
      soothingAdded = true;
      _change(() => sounds = [soothingSound, ...sounds]);
    } catch (e) {
      debugPrint('[store] soothing track not available yet, the default signal stays: $e');
    }
  }

  /// Asks for an audio file and makes it the voice of [target] (an existing sound, or a new one that is saved only
  /// now, so a picker that never answers leaves nothing behind). Null when nothing was picked; throws when the
  /// file cannot be decoded.
  Future<Sound?> importSample(Sound target) async {
    await _samples.create(recursive: true);
    final name = '${newId()}.wav';
    final title = await Native.pickSample('${_samples.path}/$name');
    if (title == null) return null;
    final x = await offThread(() => synth.loadSample(File('${_samples.path}/$name').readAsBytesSync()));
    _sampleCache[name] = x;
    final pk = synth.peaksOf(x, 32);
    var s = target.copyWith(
      wave: Wave.sample,
      sample: name,
      samplePeaks: [for (final v in pk) double.parse(v.toStringAsFixed(2))],
      trimStart: 0,
      trimEnd: () => null,
    );
    // a sound still called "Dźwięk 3" takes the file's name
    if (RegExp(r'^Dźwięk \d+$').hasMatch(s.name)) {
      final base = title.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '').trim();
      if (base.isNotEmpty) s = s.copyWith(name: base.length > 24 ? base.substring(0, 24) : base);
    }
    putSound(s);
    return s;
  }

  /// Renders [s] with [p] (or one signal) to a WAV file off the UI isolate; returns the render for drawing.
  Future<synth.Render> renderTo(String path, Sound s, [Pattern? p]) async {
    final sample = await sampleOf(s);
    final (r, bytes) = await offThread(() {
      final r = synth.render(s, p, 200, sample);
      return (r, synth.wav(r.samples));
    });
    final tmp = File('$path.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(path);
    return r;
  }

  /// Plays [s] with [p] as the alarm will sound; the editor loops it and resumes at [startMs] after an edit.
  Future<synth.Render> preview(Sound s, [Pattern? p, bool loop = false, int startMs = 0]) async {
    final r = await renderTo('$dir/preview.wav', s, p);
    if (native) await Native.play('$dir/preview.wav', loop: loop, startMs: startMs);
    return r;
  }

  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }
}
