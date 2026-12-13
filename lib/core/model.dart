/// The app's data: sounds (timbre + effects), patterns (how many signals, how loud, echoes) and alarms.
/// Pure Dart: JSON in and out, the next-ring time, the events the native scheduler plays.
library;

import 'dart:convert';
import 'dart:math' as math;

/// The voice: one of the synth's waves, or the user's own audio file ([Sound.sample]).
enum Wave { sine, triangle, bell, pad, sample }

const waveName = {
  Wave.sine: 'Sinus',
  Wave.triangle: 'Trójkąt',
  Wave.bell: 'Dzwonek',
  Wave.pad: 'Plama',
  Wave.sample: 'Sampel',
};

double _d(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
int _i(Object? v, int fallback) => v is num ? v.toInt() : fallback;

/// A saved sound preset ("Dźwięk 1"): one voice (a synth wave or a sample), its loudness, its space (reverb and
/// delay, each switched on or off) and its trim (where it starts and where its tail is cut).
/// Ready sounds for a new library (and added once to older ones). The first is the default.
const presetSounds = [
  Sound(
    id: 'pre-swit',
    name: 'Świt',
    freq: 264,
    length: 7,
    swell: .55,
    volume: .5,
    reverbMix: .45,
    reverbSize: .6,
    delayTime: .42,
    delayFeedback: .3,
    delayMix: .14,
    reverbOn: true,
    delayOn: true,
  ),
  Sound(
    id: 'pre-mgla',
    name: 'Mgła',
    wave: Wave.pad,
    freq: 196,
    length: 10,
    swell: .6,
    volume: .6,
    reverbMix: .6,
    reverbSize: .85,
    delayTime: .6,
    delayFeedback: .35,
    delayMix: .16,
    reverbOn: true,
    delayOn: true,
  ),
  Sound(
    id: 'pre-dzwon',
    name: 'Dzwon w oddali',
    wave: Wave.bell,
    freq: 392,
    length: 6,
    swell: .1,
    volume: .5,
    reverbMix: .55,
    reverbSize: .8,
    delayTime: .5,
    delayFeedback: .4,
    delayMix: .22,
    reverbOn: true,
    delayOn: true,
  ),
  Sound(
    id: 'pre-krysztal',
    name: 'Kryształ',
    wave: Wave.bell,
    freq: 784,
    length: 3.5,
    swell: .1,
    volume: .35,
    reverbMix: .5,
    reverbSize: .7,
    delayTime: .33,
    delayFeedback: .45,
    delayMix: .28,
    reverbOn: true,
    delayOn: true,
  ),
  Sound(
    id: 'pre-cieplo',
    name: 'Ciepło',
    wave: Wave.triangle,
    freq: 220,
    length: 8,
    swell: .5,
    volume: .45,
    reverbMix: .4,
    reverbSize: .5,
    delayTime: .7,
    delayFeedback: .25,
    delayMix: .12,
    reverbOn: true,
    delayOn: true,
  ),
];

/// "Kojące tło 3": the soothing track every new user gets. It is not in the app (1.3 MB): the store downloads it once
/// from the fixed GitHub Release `sounds` and then puts this sound first. EQ and level are Jacek's own settings.
const soothingUrl = 'https://github.com/JacekPodanowski/WakeUp/releases/download/sounds/soothing-3.opus';
const soothingSample = 'soothing-3.wav';
const soothingSound = Sound(
  id: 'pre-kojace',
  name: 'Kojące tło',
  wave: Wave.sample,
  sample: soothingSample,
  samplePeaks: [
    .24, .38, .23, .37, .54, .49, .83, .98, .42, .72, .71, .42, .51, .53, .52, .47,
    .76, .5, .63, .85, .7, .37, .56, .39, .52, .51, .29, .34, .27, .24, .21, .08,
  ],
  swell: .55,
  volume: .2,
  eqOn: true,
  eq: [Band(10105, -11, .3), Band(3993, -3.5, .3), Band(507, -5, 1), Band(1082, -3.5, 2)],
);

class Sound {
  const Sound({
    required this.id,
    required this.name,
    this.wave = Wave.sine,
    this.freq = 264,
    this.length = 6,
    this.swell = .55,
    this.volume = .5,
    this.reverbMix = .35,
    this.reverbSize = .6,
    this.delayTime = .45,
    this.delayFeedback = .3,
    this.delayMix = .18,
    this.reverbOn = false,
    this.delayOn = false,
    this.sample,
    this.samplePeaks = const [],
    this.trimStart = 0,
    this.trimEnd,
    this.eqOn = false,
    this.eq = const [],
  });

  final String id, name;
  final Wave wave;
  final double freq; // Hz, 110-880
  final double length; // seconds of one signal, 2-12
  final double swell; // share of the signal that rises (0.1-0.9); the rest fades out
  final double volume; // 0.05-1 of full scale for a signal at 100 %; the phone's alarm volume multiplies it
  final double reverbMix, reverbSize; // 0-1
  final double delayTime, delayFeedback, delayMix; // s, 0-0.8, 0-1
  final bool reverbOn, delayOn; // off: the effect is gone, its settings wait for the next "on"
  final String? sample; // file name in `files/samples/` (mono WAV), the voice when wave == sample
  final List<double> samplePeaks; // a small picture of the sample (0-1), for glyphs
  final double trimStart; // s cut from the voice's start
  final double? trimEnd; // s from the voice's start where the sound (tail included) ends; null = its natural end

  final bool eqOn; // the equalizer, off by default
  final List<Band> eq; // up to [maxBands]
  static const maxBands = 8;

  static const maxTrim = 300.0; // a sample up to 5 min (Decoder.MAX_SECONDS)

  /// The effect levels the synth uses: zero when switched off.
  double get reverb => reverbOn ? reverbMix : 0;
  double get delay => delayOn ? delayMix : 0;
  bool get trimmed => trimStart > 0 || trimEnd != null;

  /// The bands the synth applies: none when the equalizer is off.
  List<Band> get bands => eqOn ? eq : const [];

  Sound copyWith({
    String? id,
    String? name,
    Wave? wave,
    double? freq,
    double? length,
    double? swell,
    double? volume,
    double? reverbMix,
    double? reverbSize,
    double? delayTime,
    double? delayFeedback,
    double? delayMix,
    bool? reverbOn,
    bool? delayOn,
    String? sample,
    List<double>? samplePeaks,
    double? trimStart,
    double? Function()? trimEnd,
    bool? eqOn,
    List<Band>? eq,
  }) => Sound(
    id: id ?? this.id,
    name: name ?? this.name,
    wave: wave ?? this.wave,
    freq: freq ?? this.freq,
    length: length ?? this.length,
    swell: swell ?? this.swell,
    volume: volume ?? this.volume,
    reverbMix: reverbMix ?? this.reverbMix,
    reverbSize: reverbSize ?? this.reverbSize,
    delayTime: delayTime ?? this.delayTime,
    delayFeedback: delayFeedback ?? this.delayFeedback,
    delayMix: delayMix ?? this.delayMix,
    reverbOn: reverbOn ?? this.reverbOn,
    delayOn: delayOn ?? this.delayOn,
    sample: sample ?? this.sample,
    samplePeaks: samplePeaks ?? this.samplePeaks,
    trimStart: trimStart ?? this.trimStart,
    trimEnd: trimEnd != null ? trimEnd() : this.trimEnd,
    eqOn: eqOn ?? this.eqOn,
    eq: eq ?? this.eq,
  );

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'samplePeaks': samplePeaks, ..._audio()};

  Map<String, Object?> _audio() => {
    'wave': wave.name,
    'freq': freq,
    'length': length,
    'swell': swell,
    'volume': volume,
    'reverbMix': reverbMix,
    'reverbSize': reverbSize,
    'delayTime': delayTime,
    'delayFeedback': delayFeedback,
    'delayMix': delayMix,
    'reverbOn': reverbOn,
    'delayOn': delayOn,
    'sample': sample,
    'trimStart': trimStart,
    'trimEnd': trimEnd,
    'eqOn': eqOn,
    'eq': [for (final b in eq) b.toJson()],
  };

  factory Sound.fromJson(Map<String, Object?> j) {
    final sample = j['sample'] as String?;
    var wave = Wave.values.firstWhere((w) => w.name == j['wave'], orElse: () => Wave.sine);
    if (wave == Wave.sample && sample == null) wave = Wave.sine;
    final trimStart = _d(j['trimStart'], 0).clamp(0.0, maxTrim);
    return Sound(
      id: j['id'] as String,
      name: j['name'] as String? ?? 'Dźwięk',
      wave: wave,
      freq: _d(j['freq'], 264).clamp(110, 880),
      length: _d(j['length'], 6).clamp(2, 12),
      swell: _d(j['swell'], .55).clamp(.1, .9),
      volume: _d(j['volume'], .5).clamp(.05, 1),
      reverbMix: _d(j['reverbMix'], .35).clamp(0, 1),
      reverbSize: _d(j['reverbSize'], .6).clamp(0, 1),
      delayTime: _d(j['delayTime'], .45).clamp(.05, 1),
      delayFeedback: _d(j['delayFeedback'], .3).clamp(0, .8),
      delayMix: _d(j['delayMix'], .18).clamp(0, 1),
      // a sound saved before the switches existed keeps sounding the same
      reverbOn: j['reverbOn'] != false,
      delayOn: j['delayOn'] != false,
      sample: sample,
      samplePeaks: [for (final v in j['samplePeaks'] as List? ?? const []) _d(v, 0).clamp(0.0, 1.0)],
      trimStart: trimStart,
      trimEnd: j['trimEnd'] is num ? _d(j['trimEnd'], 0).clamp(trimStart + .2, maxTrim + 60) : null,
      eqOn: j['eqOn'] == true,
      eq: [for (final b in j['eq'] as List? ?? const []) Band.fromJson((b as Map).cast())].take(maxBands).toList(),
    );
  }

  /// Everything that changes the rendered audio (not the name).
  String get audioKey => jsonEncode(_audio());
}

/// One equalizer band: around [freq] the sound gets [gain] dB louder (or quieter, below zero); [q] is how
/// narrow: 0.3 takes a wide stretch, 8 only a thin slice around [freq].
class Band {
  const Band(this.freq, this.gain, [this.q = 1]);
  final double freq; // Hz, 30-16000
  final double gain; // dB, -18..+12
  final double q; // 0.3-8
  static const minFreq = 30.0, maxFreq = 16000.0, minGain = -18.0, maxGain = 12.0, minQ = .3, maxQ = 8.0;
  Band copyWith({double? freq, double? gain, double? q}) => Band(freq ?? this.freq, gain ?? this.gain, q ?? this.q);
  Map<String, Object?> toJson() => {'freq': freq, 'gain': gain, 'q': q};
  factory Band.fromJson(Map<String, Object?> j) => Band(
    _d(j['freq'], 1000).clamp(minFreq, maxFreq),
    _d(j['gain'], 0).clamp(minGain, maxGain),
    _d(j['q'], 1).clamp(minQ, maxQ),
  );
  @override
  bool operator ==(Object other) => other is Band && other.freq == freq && other.gain == gain && other.q == q;
  @override
  int get hashCode => Object.hash(freq, gain, q);
}

/// An echo: the whole rhythm again, [afterMin] minutes after the alarm, at [gain] of its loudness.
class Echo {
  const Echo(this.afterMin, this.gain);
  final int afterMin; // 5-240
  final double gain; // 0.1-1
  Map<String, Object?> toJson() => {'afterMin': afterMin, 'gain': gain};
  factory Echo.fromJson(Map<String, Object?> j) =>
      Echo(_i(j['afterMin'], 15).clamp(1, 240), _d(j['gain'], .8).clamp(.05, 1));
}

/// Ready rhythms, added once to every library. "Normalny" plays the sound once at full level: the base rhythm, and
/// the right one for a long sample that is a whole wake-up by itself.
const presetPatterns = [
  Pattern(id: 'pre-normalny', name: 'Normalny', gains: [1.0], gap: 0),
];

/// A saved rhythm preset ("Rytm 1"): how many signals, how loud each is, the pause between them, the echoes later.
class Pattern {
  const Pattern({
    required this.id,
    required this.name,
    this.gains = const [.4, .7, 1.0],
    this.gap = 6,
    this.echoes = const [],
  });
  final String id, name;
  final List<double> gains; // 1-8 signals, each 0.02-1 of the sound's volume
  final double gap; // seconds between signals, 0-20
  final List<Echo> echoes; // sorted by afterMin

  static const maxSignals = 8;
  static const maxEchoes = 4;

  Pattern copyWith({String? id, String? name, List<double>? gains, double? gap, List<Echo>? echoes}) => Pattern(
    id: id ?? this.id,
    name: name ?? this.name,
    gains: gains ?? this.gains,
    gap: gap ?? this.gap,
    echoes: echoes ?? this.echoes,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'gains': gains,
    'gap': gap,
    'echoes': [for (final e in echoes) e.toJson()],
  };

  factory Pattern.fromJson(Map<String, Object?> j) {
    final gains = [for (final g in (j['gains'] as List? ?? const [])) _d(g, .5).clamp(.02, 1.0)];
    final echoes = [for (final e in (j['echoes'] as List? ?? const [])) Echo.fromJson((e as Map).cast())]
      ..sort((a, b) => a.afterMin.compareTo(b.afterMin));
    return Pattern(
      id: j['id'] as String,
      name: j['name'] as String? ?? 'Rytm',
      gains: gains.isEmpty ? const [.5] : gains.take(maxSignals).toList(),
      gap: _d(j['gap'], 6).clamp(0, 20),
      echoes: echoes.take(maxEchoes).toList(),
    );
  }

  String get audioKey => jsonEncode({'gains': gains, 'gap': gap});
}

/// An alarm: a clock time (once or on chosen weekdays) or a delay ("za 4 godz."), with its sound and rhythm.
class Alarm {
  const Alarm({
    required this.id,
    this.hour = 6,
    this.minute = 0,
    this.days = const {},
    this.afterMinutes,
    this.fireAt,
    this.enabled = true,
    required this.soundId,
    required this.patternId,
  });

  final String id;
  final int hour, minute;
  final Set<int> days; // DateTime.monday (1) .. DateTime.sunday (7); empty = once
  final int? afterMinutes; // set for a delay alarm ("za")
  final int? fireAt; // ms since epoch for one-time alarms (delay or once at a time), set when armed
  final bool enabled;
  final String soundId, patternId;

  bool get isDelay => afterMinutes != null;
  bool get isWeekly => !isDelay && days.isNotEmpty;

  Alarm copyWith({
    int? hour,
    int? minute,
    Set<int>? days,
    int? Function()? afterMinutes,
    int? Function()? fireAt,
    bool? enabled,
    String? soundId,
    String? patternId,
  }) => Alarm(
    id: id,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: days ?? this.days,
    afterMinutes: afterMinutes != null ? afterMinutes() : this.afterMinutes,
    fireAt: fireAt != null ? fireAt() : this.fireAt,
    enabled: enabled ?? this.enabled,
    soundId: soundId ?? this.soundId,
    patternId: patternId ?? this.patternId,
  );

  /// The same alarm armed now: one-time alarms get their ring time fixed.
  Alarm armed(DateTime now) {
    if (isDelay) {
      return copyWith(enabled: true, fireAt: () => now.add(Duration(minutes: afterMinutes!)).millisecondsSinceEpoch);
    }
    if (days.isEmpty) {
      return copyWith(enabled: true, fireAt: () => nextAtClock(now, hour, minute).millisecondsSinceEpoch);
    }
    return copyWith(enabled: true, fireAt: () => null);
  }

  /// The next time the alarm itself rings (not its echoes), or null when it will not ring again.
  DateTime? nextRing(DateTime now) {
    if (!enabled) return null;
    if (!isWeekly) {
      if (fireAt == null) return null;
      final t = DateTime.fromMillisecondsSinceEpoch(fireAt!);
      return t.isAfter(now) ? t : null;
    }
    for (var add = 0; add <= 7; add++) {
      final day = DateTime(now.year, now.month, now.day + add, hour, minute);
      if (days.contains(day.weekday) && day.isAfter(now)) return day;
    }
    return null;
  }

  /// True while the alarm or one of its echoes is still ahead.
  bool alive(DateTime now, Pattern p) {
    if (!enabled) return false;
    if (isWeekly) return true;
    if (fireAt == null) return false;
    final last = fireAt! + (p.echoes.isEmpty ? 0 : p.echoes.last.afterMin) * 60000;
    return last > now.millisecondsSinceEpoch;
  }

  /// A timer ("za 20 min") whose ring and echoes have all passed: it was a one-off, so it is deleted.
  bool spent(DateTime now, Pattern p) => isDelay && fireAt != null && !copyWith(enabled: true).alive(now, p);

  Map<String, Object?> toJson() => {
    'id': id,
    'hour': hour,
    'minute': minute,
    'days': (days.toList()..sort()),
    'afterMinutes': afterMinutes,
    'fireAt': fireAt,
    'enabled': enabled,
    'soundId': soundId,
    'patternId': patternId,
  };

  factory Alarm.fromJson(Map<String, Object?> j) => Alarm(
    id: j['id'] as String,
    hour: _i(j['hour'], 6).clamp(0, 23),
    minute: _i(j['minute'], 0).clamp(0, 59),
    days: {for (final d in (j['days'] as List? ?? const [])) _i(d, 1).clamp(1, 7)},
    afterMinutes: j['afterMinutes'] is num ? _i(j['afterMinutes'], 60).clamp(1, 24 * 60) : null,
    fireAt: j['fireAt'] is num ? (j['fireAt'] as num).toInt() : null,
    enabled: j['enabled'] != false,
    soundId: j['soundId'] as String? ?? '',
    patternId: j['patternId'] as String? ?? '',
  );
}

/// The next moment the wall clock shows [hour]:[minute], strictly after [now].
DateTime nextAtClock(DateTime now, int hour, int minute) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  return today.isAfter(now) ? today : DateTime(now.year, now.month, now.day + 1, hour, minute);
}

/// One sound the native scheduler will play: when, which file, how loud. Weekly events repeat every 7 days.
class RingEvent {
  const RingEvent(this.at, this.weekly, this.wav, this.gain, this.alarmId);
  final int at;
  final bool weekly;
  final String wav;
  final double gain;
  final String alarmId;
  Map<String, Object?> toJson() => {'at': at, 'weekly': weekly, 'wav': wav, 'gain': gain, 'alarmId': alarmId};
}

/// Every future ring of [a] (the alarm and its echoes) for the native scheduler.
List<RingEvent> eventsFor(Alarm a, Pattern p, String wav, DateTime now) {
  if (!a.enabled) return const [];
  final offsets = <(int, double)>[(0, 1.0), for (final e in p.echoes) (e.afterMin, e.gain)];
  final out = <RingEvent>[];
  if (a.isWeekly) {
    for (final d in a.days) {
      // the first occurrence of this weekday at the alarm's time, today or later (may be in the past today:
      // the native side rolls weekly events forward by whole weeks)
      final base = DateTime(now.year, now.month, now.day + ((d - now.weekday) % 7), a.hour, a.minute);
      for (final (m, g) in offsets) {
        out.add(RingEvent(base.add(Duration(minutes: m)).millisecondsSinceEpoch, true, wav, g, a.id));
      }
    }
  } else if (a.fireAt != null) {
    for (final (m, g) in offsets) {
      final at = a.fireAt! + m * 60000;
      if (at > now.millisecondsSinceEpoch) out.add(RingEvent(at, false, wav, g, a.id));
    }
  }
  return out;
}

/// Random signals by day: [count] a day (0 = off) at random moments between hours [from] and [to]. They train the
/// habit of a reality check; they ring the default sound and rhythm, with no echoes.
class RandomSignals {
  const RandomSignals({this.count = 0, this.from = 10, this.to = 22});
  final int count, from, to;
  bool get on => count > 0;

  RandomSignals copyWith({int? count, int? from, int? to}) =>
      RandomSignals(count: count ?? this.count, from: from ?? this.from, to: to ?? this.to);

  Map<String, Object?> toJson() => {'count': count, 'from': from, 'to': to};

  factory RandomSignals.fromJson(Map<String, Object?> j) {
    final from = _i(j['from'], 10).clamp(0, 23);
    return RandomSignals(count: _i(j['count'], 0).clamp(0, 10), from: from, to: _i(j['to'], 22).clamp(from + 1, 24));
  }
}

/// The moments of one [day] the random signals ring: [r.count] of them inside the window, at least 20 minutes
/// apart (less only when the window is too short for that). The same day and settings always give the same moments,
/// so syncing again never reshuffles them.
List<DateTime> randomTimes(DateTime day, RandomSignals r) {
  if (!r.on) return const [];
  final width = (r.to - r.from) * 60;
  final gap = math.min(20, width ~/ r.count);
  final slack = width - (r.count - 1) * gap;
  final rnd = math.Random(day.year * 10000 + day.month * 100 + day.day + r.count * 7919 + r.from * 104729 + r.to * 1299709);
  final offsets = [for (var i = 0; i < r.count; i++) rnd.nextInt(slack)]..sort();
  return [for (var i = 0; i < r.count; i++) DateTime(day.year, day.month, day.day, r.from, offsets[i] + i * gap)];
}

/// How many days ahead the random signals are written to `schedule.json`: the native side cannot draw new ones, so
/// they last this long without the app being opened (opening it tops them up).
const randomDays = 14;

/// The random signals of [r] from [now] on, as ring events of [wav] (the default rhythm, no echoes).
List<RingEvent> randomEvents(RandomSignals r, String wav, DateTime now) => [
  for (var d = 0; d < randomDays && r.on; d++)
    for (final t in randomTimes(DateTime(now.year, now.month, now.day + d), r))
      if (t.isAfter(now)) RingEvent(t.millisecondsSinceEpoch, false, wav, 1.0, 'random'),
];
