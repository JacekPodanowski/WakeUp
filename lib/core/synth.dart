/// The synthesizer: renders a sound + pattern to mono 16-bit PCM (WAV). Pure Dart, runs in an isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'model.dart';

const sampleRate = 24000;

/// The rendered audio plus a light picture of it for drawing.
class Render {
  Render(this.samples, this.peaks);
  final Float32List samples;
  final Float32List peaks; // max |sample| per bucket, 0-1
  double get seconds => samples.length / sampleRate;
}

/// The alarm sound: every signal of [p] at its level times the sound's volume, through delay and reverb.
/// Without [p], one signal at 100 % (the sound editor's loop).
Render render(Sound s, [Pattern? p, int peakCount = 240]) {
  final gains = [
    for (final g in p?.gains ?? const [1.0]) g * s.volume,
  ];
  final gap = p?.gap ?? 0;
  final sig = (s.length * sampleRate).round();
  final step = ((s.length + gap) * sampleRate).round();
  final tail = ((.6 + 3.4 * s.reverbSize) * s.reverbMix + s.delayTime * 6 * s.delayFeedback * s.delayMix + .3) * sampleRate;
  final n = step * (gains.length - 1) + sig + tail.round();
  final dry = Float64List(n);

  final voice = _voice(s, sig);
  for (var k = 0; k < gains.length; k++) {
    final o = k * step;
    final g = gains[k];
    for (var i = 0; i < sig; i++) {
      dry[o + i] += voice[i] * g;
    }
  }

  final wet = _delay(dry, s);
  _reverb(wet, s);

  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    // gentle soft clip: inaudible at our quiet levels, protects against a stacked feedback
    final x = wet[i];
    out[i] = (x.abs() < .8 ? x : x.sign * (.8 + .2 * _tanh((x.abs() - .8) / .2))).toDouble();
  }
  return Render(out, peaksOf(out, peakCount));
}

/// One signal at full scale: the oscillator times its swell (rise, then fade to silence).
Float64List _voice(Sound s, int len) {
  final v = Float64List(len);
  final rise = math.max(1, (len * s.swell).round());
  final w = 2 * math.pi * s.freq / sampleRate;
  final rnd = math.Random(7);
  final shimmer = rnd.nextDouble() * 2 * math.pi;
  for (var i = 0; i < len; i++) {
    final t = i * w;
    double x;
    switch (s.wave) {
      case Wave.sine:
        x = math.sin(t);
      case Wave.triangle:
        // a softened triangle: the first three odd harmonics only, no buzz
        x = (math.sin(t) - math.sin(3 * t) / 9 + math.sin(5 * t) / 25) * .81;
      case Wave.bell:
        final sec = i / sampleRate;
        x = math.sin(t) * .62 + math.sin(t * 2.0 + shimmer) * .25 * math.exp(-sec * .9) + math.sin(t * 3.01) * .13 * math.exp(-sec * 1.6);
      case Wave.pad:
        x = (math.sin(t * .996) + math.sin(t * 1.004 + shimmer) + .35 * math.sin(t * 2.002)) / 2.35;
    }
    // swell: sin² up over `rise`, cos² down over the rest, so it starts and ends in silence
    final double env = i < rise
        ? math.pow(math.sin(math.pi / 2 * i / rise), 2).toDouble()
        : math.pow(math.cos(math.pi / 2 * (i - rise) / math.max(1, len - rise)), 2).toDouble();
    v[i] = x * env;
  }
  return v;
}

Float64List _delay(Float64List x, Sound s) {
  if (s.delayMix <= 0) return Float64List.fromList(x);
  final d = math.max(1, (s.delayTime * sampleRate).round());
  final buf = Float64List(d);
  final out = Float64List(x.length);
  var p = 0;
  double lp = 0;
  for (var i = 0; i < x.length; i++) {
    final echo = buf[p];
    // a soft low-pass inside the loop: each repeat is darker, like a tape echo
    lp += (echo - lp) * .45;
    buf[p] = x[i] + lp * s.delayFeedback;
    p = (p + 1) % d;
    out[i] = x[i] + echo * s.delayMix;
  }
  return out;
}

/// A small Freeverb: 4 damped combs in parallel, 2 allpasses in series, mixed in place.
void _reverb(Float64List x, Sound s) {
  if (s.reverbMix <= 0) return;
  final scale = sampleRate / 44100;
  final fb = .7 + .26 * s.reverbSize;
  const damp = .35;
  final combs = [1116, 1188, 1277, 1356].map((l) => _Comb((l * scale * (.6 + .6 * s.reverbSize)).round(), fb, damp)).toList();
  final aps = [556, 441].map((l) => _Allpass((l * scale).round())).toList();
  for (var i = 0; i < x.length; i++) {
    final inp = x[i] * .25;
    var y = 0.0;
    for (final c in combs) {
      y += c.tick(inp);
    }
    for (final a in aps) {
      y = a.tick(y);
    }
    x[i] = x[i] * (1 - s.reverbMix * .5) + y * s.reverbMix;
  }
}

class _Comb {
  _Comb(int len, this.fb, this.damp) : buf = Float64List(math.max(1, len));
  final Float64List buf;
  final double fb, damp;
  int p = 0;
  double store = 0;
  double tick(double x) {
    final y = buf[p];
    store = y * (1 - damp) + store * damp;
    buf[p] = x + store * fb;
    p = (p + 1) % buf.length;
    return y;
  }
}

class _Allpass {
  _Allpass(int len) : buf = Float64List(math.max(1, len));
  final Float64List buf;
  int p = 0;
  double tick(double x) {
    final b = buf[p];
    final y = -x + b;
    buf[p] = x + b * .5;
    p = (p + 1) % buf.length;
    return y;
  }
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

Float32List peaksOf(Float32List x, int count) {
  final out = Float32List(count);
  if (x.isEmpty) return out;
  final per = x.length / count;
  for (var b = 0; b < count; b++) {
    final from = (b * per).floor();
    final to = math.min(x.length, ((b + 1) * per).floor());
    var m = 0.0;
    for (var i = from; i < to; i += 4) {
      final v = x[i].abs();
      if (v > m) m = v;
    }
    out[b] = m;
  }
  return out;
}

/// Mono 16-bit PCM WAV bytes.
Uint8List wav(Float32List x) {
  final data = x.length * 2;
  final b = ByteData(44 + data);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + data, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, data, Endian.little);
  for (var i = 0; i < x.length; i++) {
    b.setInt16(44 + i * 2, (x[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}
