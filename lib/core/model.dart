/// The app's data: sounds (timbre + effects), patterns (how many signals, how loud, echoes) and alarms.
/// Pure Dart: JSON in and out, the next-ring time, the events the native scheduler plays.
library;

import 'dart:convert';

enum Wave { sine, triangle, bell, pad }

const waveName = {Wave.sine: 'Sinus', Wave.triangle: 'Trójkąt', Wave.bell: 'Dzwonek', Wave.pad: 'Plama'};

double _d(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
int _i(Object? v, int fallback) => v is num ? v.toInt() : fallback;

/// A saved sound preset ("Dźwięk 1"): one synthesizer voice, its loudness and its space (reverb, delay).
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
  });

  final String id, name;
  final Wave wave;
  final double freq; // Hz, 110-880
  final double length; // seconds of one signal, 2-12
  final double swell; // share of the signal that rises (0.1-0.9); the rest fades out
  final double volume; // 0.05-1 of full scale for a signal at 100 %; the phone's alarm volume multiplies it
  final double reverbMix, reverbSize; // 0-1
  final double delayTime, delayFeedback, delayMix; // s, 0-0.8, 0-1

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
  );

  Map<String, Object?> toJson() => {'id': id, 'name': name, ..._audio()};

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
  };

  factory Sound.fromJson(Map<String, Object?> j) => Sound(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'Dźwięk',
    wave: Wave.values.firstWhere((w) => w.name == j['wave'], orElse: () => Wave.sine),
    freq: _d(j['freq'], 264).clamp(110, 880),
    length: _d(j['length'], 6).clamp(2, 12),
    swell: _d(j['swell'], .55).clamp(.1, .9),
    volume: _d(j['volume'], .5).clamp(.05, 1),
    reverbMix: _d(j['reverbMix'], .35).clamp(0, 1),
    reverbSize: _d(j['reverbSize'], .6).clamp(0, 1),
    delayTime: _d(j['delayTime'], .45).clamp(.05, 1),
    delayFeedback: _d(j['delayFeedback'], .3).clamp(0, .8),
    delayMix: _d(j['delayMix'], .18).clamp(0, 1),
  );

  /// Everything that changes the rendered audio (not the name).
  String get audioKey => jsonEncode(_audio());
}

/// An echo: the whole rhythm again, [afterMin] minutes after the alarm, at [gain] of its loudness.
class Echo {
  const Echo(this.afterMin, this.gain);
  final int afterMin; // 5-240
  final double gain; // 0.1-1
  Map<String, Object?> toJson() => {'afterMin': afterMin, 'gain': gain};
  factory Echo.fromJson(Map<String, Object?> j) => Echo(_i(j['afterMin'], 15).clamp(1, 240), _d(j['gain'], .8).clamp(.05, 1));
}

/// A saved rhythm preset ("Rytm 1"): how many signals, how loud each is, the pause between them, the echoes later.
class Pattern {
  const Pattern({required this.id, required this.name, this.gains = const [.4, .7, 1.0], this.gap = 6, this.echoes = const []});
  final String id, name;
  final List<double> gains; // 1-8 signals, each 0.02-1 of the sound's volume
  final double gap; // seconds between signals, 0-20
  final List<Echo> echoes; // sorted by afterMin

  static const maxSignals = 8;
  static const maxEchoes = 4;

  Pattern copyWith({String? id, String? name, List<double>? gains, double? gap, List<Echo>? echoes}) =>
      Pattern(id: id ?? this.id, name: name ?? this.name, gains: gains ?? this.gains, gap: gap ?? this.gap, echoes: echoes ?? this.echoes);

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
    if (isDelay) return copyWith(enabled: true, fireAt: () => now.add(Duration(minutes: afterMinutes!)).millisecondsSinceEpoch);
    if (days.isEmpty) return copyWith(enabled: true, fireAt: () => nextAtClock(now, hour, minute).millisecondsSinceEpoch);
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
