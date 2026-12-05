/// The synthesizer: renders a sound (a synth wave or a sample) + pattern to mono 16-bit PCM (WAV). Pure Dart, runs in an isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'model.dart';

/// The phone's own output rate: no resampling on the way to the speaker.
const sampleRate = 48000;

/// The rendered audio plus a light picture of it for drawing.
class Render {
  Render(this.samples, this.peaks, [Float32List? view, this.viewSeconds = 0]) : view = view ?? peaks;
  final Float32List samples;
  final Float32List peaks; // max |sample| per bucket, 0-1
  /// One sound only (no rhythm): the whole untrimmed sound from the voice's start to its natural end, for the trim
  /// editor. The played part starts at [Sound.trimStart] on this axis.
  final Float32List view;
  final double viewSeconds;
  double get seconds => samples.length / sampleRate;
}

/// The alarm sound: one signal (voice, delay, reverb, then trimmed), laid out at every level of [p] times the
/// sound's volume. Without [p], one signal at 100 % (the sound editor's loop). Delay and reverb are linear, so one
/// signal through the effects, summed, sounds the same as all signals through them, and costs a fraction.
/// [sample] is the sound's own file at [sampleRate] (see [loadSample]) when its wave is [Wave.sample].
Render render(Sound s, [Pattern? p, int peakCount = 240, Float32List? sample]) {
  // 32-bit buffers, worked in place: a 2-3 min sample stays a few tens of MB on the phone
  final source = _source(s, sample);
  final int from = (s.trimStart * sampleRate).round().clamp(0, math.max(0, source.length - sampleRate ~/ 5));
  final voiceLen = source.length - from;
  final tail = ((s.reverb > 0 ? _rt60(s) * .85 : 0) + _delayRing(s) + .4) * sampleRate;
  final natural = voiceLen + tail.round();
  final unit = Float32List(natural)..setRange(0, voiceLen, source, from);
  // the start cut into a sound fades in, so it never starts on a hard edge
  _fadeIn(unit, (.012 * sampleRate).round());
  final wet = _delay(unit, s);
  _reverb(wet, s);
  _equalize(wet, s.bands);
  _fadeOut(wet, natural, (.4 * sampleRate).round()); // the natural end: a long fade to true silence

  // the editor's picture before the cut: the dry start that was cut, then the whole natural sound
  final view = p != null ? null : peaksBy(from + natural, (i) => i < from ? source[i] : wet[i - from], peakCount);

  final int cut = s.trimEnd == null
      ? natural
      : ((s.trimEnd! - s.trimStart) * sampleRate).round().clamp(sampleRate ~/ 5, natural);
  if (cut < natural) _fadeOut(wet, cut, math.min((.3 * sampleRate).round(), cut ~/ 4)); // a cut tail fades out

  final gains = [
    for (final g in p?.gains ?? const [1.0]) g * s.volume,
  ];
  final step = math.min(voiceLen, cut) + ((p?.gap ?? 0) * sampleRate).round();
  final n = step * (gains.length - 1) + cut;
  final Float32List out;
  if (gains.length == 1) {
    out = Float32List.sublistView(wet, 0, cut);
    for (var i = 0; i < cut; i++) {
      out[i] *= gains[0];
    }
  } else {
    out = Float32List(n);
    for (var k = 0; k < gains.length; k++) {
      final o = k * step, g = gains[k];
      for (var i = 0; i < cut; i++) {
        out[o + i] += wet[i] * g;
      }
    }
  }

  // a stacked feedback is scaled down, never clipped
  var peak = 0.0;
  for (final v in out) {
    if (v.abs() > peak) peak = v.abs();
  }
  final norm = peak > .95 ? .95 / peak : 1.0;
  if (norm != 1) {
    for (var i = 0; i < n; i++) {
      out[i] *= norm;
    }
  }
  final res = Float32List.fromList(out); // its own, right-sized buffer
  final peaks = peaksOf(res, peakCount);
  if (view == null) return Render(res, peaks);
  final k = s.volume * norm;
  for (var i = 0; i < view.length; i++) {
    view[i] = math.min(1, view[i] * k);
  }
  return Render(res, peaks, view, (from + natural) / sampleRate);
}

/// The whole voice at full scale before any trim: the synth's signal, or the sample (a sine when it is missing).
Float32List _source(Sound s, Float32List? sample) {
  if (s.wave == Wave.sample && sample != null && sample.length > sampleRate ~/ 5) {
    final v = Float32List.fromList(sample);
    final edge = (.01 * sampleRate).round(); // a file may start or end mid-wave
    _fadeIn(v, edge);
    _fadeOut(v, v.length, edge);
    return v;
  }
  return _voice(s.wave == Wave.sample ? s.copyWith(wave: Wave.sine) : s, (s.length * sampleRate).round());
}

/// sin² in over the first [len] samples.
void _fadeIn(Float32List x, int len) {
  for (var i = 0; i < len && i < x.length; i++) {
    x[i] *= math.pow(math.sin(math.pi / 2 * i / len), 2);
  }
}

/// cos² out over the last [len] samples before [end], to exactly zero at the last one.
void _fadeOut(Float32List x, int end, int len) {
  if (len <= 0) return;
  for (var i = math.max(0, end - len); i < end; i++) {
    x[i] *= math.pow(math.cos(math.pi / 2 * (i - (end - len) + 1) / len), 2);
  }
}

/// A decoded file (mono 16-bit WAV, any rate) at [sampleRate], its peak at 0.9.
Float32List loadSample(Uint8List bytes) {
  final b = ByteData.sublistView(bytes);
  if (bytes.length < 44 || String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF') {
    throw const FormatException('sample is not a WAV file');
  }
  final rate = b.getUint32(24, Endian.little);
  var o = 12, dataAt = -1, dataLen = 0;
  while (o + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(o, o + 4));
    final len = b.getUint32(o + 4, Endian.little);
    if (id == 'data') {
      dataAt = o + 8;
      dataLen = math.min(len, bytes.length - dataAt);
      break;
    }
    o += 8 + len + (len & 1);
  }
  if (dataAt < 0 || rate <= 0) throw const FormatException('sample WAV has no data');
  final count = dataLen ~/ 2;
  final ratio = rate / sampleRate;
  final n = (count / ratio).floor();
  final out = Float32List(n);
  var peak = 0.0;
  for (var i = 0; i < n; i++) {
    final pos = i * ratio;
    final j = pos.floor();
    final t = pos - j;
    final a = b.getInt16(dataAt + j * 2, Endian.little) / 32768;
    final c = j + 1 < count ? b.getInt16(dataAt + (j + 1) * 2, Endian.little) / 32768 : a;
    out[i] = a + (c - a) * t;
    if (out[i].abs() > peak) peak = out[i].abs();
  }
  if (peak > 0) {
    final k = .9 / peak;
    for (var i = 0; i < n; i++) {
      out[i] *= k;
    }
  }
  return out;
}

/// One signal at full scale: the oscillator times its swell (rise, then fade to silence).
Float32List _voice(Sound s, int len) {
  final v = Float32List(len);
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
        x =
            math.sin(t) * .62 +
            math.sin(t * 2.0 + shimmer) * .25 * math.exp(-sec * .9) +
            math.sin(t * 3.01) * .13 * math.exp(-sec * 1.6);
      case Wave.pad:
        x = (math.sin(t * .996) + math.sin(t * 1.004 + shimmer) + .35 * math.sin(t * 2.002)) / 2.35;
      case Wave.sample: // never here: a sample is its own voice (see _source)
        x = math.sin(t);
    }
    // swell: sin² up over `rise`, cos² down over the rest, so it starts and ends in silence
    final double env = i < rise
        ? math.pow(math.sin(math.pi / 2 * i / rise), 2).toDouble()
        : math.pow(math.cos(math.pi / 2 * (i - rise) / math.max(1, len - rise)), 2).toDouble();
    v[i] = x * env;
  }
  return v;
}

/// Bump when the sound of the same settings changes: renders are cached by settings, this makes them re-render.
const engine = 3;

double _rt60(Sound s) => 1.2 + 4.8 * s.reverbSize; // seconds to fade by 60 dB

/// How long the delay keeps repeating until it is below hearing.
double _delayRing(Sound s) {
  if (s.delay <= 0 || s.delayFeedback <= .01) return s.delay > 0 ? s.delayTime : 0;
  final repeats = math.log(.002 / s.delay) / math.log(s.delayFeedback * .9);
  return math.min(10, s.delayTime * (repeats.clamp(1, 40) + 1));
}

/// A soft tape echo: each repeat is darker (low-pass), a little smeared (an allpass in the loop) and gently
/// wobbling (a slow, tiny change of the delay time), so the repeats blur into the reverb instead of ticking.
Float32List _delay(Float32List x, Sound s) {
  if (s.delay <= 0) return x;
  final d = s.delayTime * sampleRate;
  final depth = .0008 * sampleRate; // 0.8 ms of wow
  final line = _Line((d + depth + 4).ceil());
  final smear = _Allpass((.0071 * sampleRate).round(), .45);
  final lp = _OnePole(2800), hp = _OnePole(140);
  final wow = _Osc(.31);
  final out = Float32List(x.length);
  final fb = s.delayFeedback * .9;
  for (var i = 0; i < x.length; i++) {
    final echo = line.read(d + depth * (1 + wow.next()) / 2);
    var r = lp.low(echo);
    r -= hp.low(r); // no boom building up in the loop
    line.write(x[i] + smear.tick(r) * fb);
    out[i] = x[i] + echo * s.delay;
  }
  return out;
}

/// A smooth hall: pre-delay, four diffusing allpasses, then an 8-line feedback delay network (Householder mix,
/// darkening in every line, slowly modulated lengths). Dense and even, with no metallic ring or flutter.
void _reverb(Float32List x, Sound s) {
  if (s.reverb <= 0) return;
  const sr = sampleRate;
  final size = .55 + .9 * s.reverbSize;
  final rt = _rt60(s);
  final pre = _Line((.012 + .02 * s.reverbSize) * sr ~/ 1 + 2);
  final preLen = (.012 + .02 * s.reverbSize) * sr;
  final diff = [
    for (final (ms, g) in const [(4.77, .72), (3.59, .72), (12.73, .62), (9.31, .62)])
      _Allpass((ms / 1000 * sr).round(), g),
  ];
  const ms = [29.7, 37.1, 41.1, 43.7, 53.3, 59.9, 67.1, 73.3];
  const rates = [.11, .17, .23, .13, .29, .19, .07, .31];
  final depth = .0006 * sr; // 0.6 ms of slow drift breaks up the resonances
  final lens = [for (final m in ms) m / 1000 * sr * size];
  final lines = [for (final l in lens) _Line((l + depth + 4).ceil())];
  final gains = Float64List.fromList([for (final l in lens) math.pow(10, -3 * l / (rt * sr)).toDouble()]);
  final damp = [for (var k = 0; k < 8; k++) _OnePole(5200 - 2400 * s.reverbSize)];
  final mods = [for (var k = 0; k < 8; k++) _Osc(rates[k], k * .7)];
  final o = Float64List(8);
  for (var i = 0; i < x.length; i++) {
    pre.write(x[i]);
    var inp = pre.read(preLen);
    for (final a in diff) {
      inp = a.tick(inp);
    }
    var sum = 0.0;
    for (var k = 0; k < 8; k++) {
      o[k] = damp[k].low(lines[k].read(lens[k] + depth * (1 + mods[k].next()) / 2));
      sum += o[k];
    }
    final h = sum * .25; // Householder: o - 2/N * sum
    var wet = 0.0;
    for (var k = 0; k < 8; k++) {
      lines[k].write((o[k] - h) * gains[k] + inp * .35);
      wet += k.isEven ? o[k] : -o[k];
    }
    x[i] = x[i] * (1 - s.reverb * .45) + wet * .42 * s.reverb;
  }
}

/// The equalizer: one peaking filter (RBJ biquad) per band, on the finished sound (effects included), so what
/// the chart shows is what is heard.
void _equalize(Float32List x, List<Band> bands) {
  for (final b in bands) {
    if (b.gain.abs() < .05) continue;
    final (b0, b1, b2, a1, a2) = peaking(b);
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    for (var i = 0; i < x.length; i++) {
      final v = x[i];
      final y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = v;
      y2 = y1;
      y1 = y;
      x[i] = y;
    }
  }
}

/// Width of every band: about 1.4 octaves, broad enough to sound natural, narrow enough to aim.
const bandQ = 1.0;

/// Normalized biquad coefficients (b0, b1, b2, a1, a2) of a peaking band at [sampleRate].
(double, double, double, double, double) peaking(Band b) {
  final a = math.pow(10, b.gain / 40).toDouble();
  final w = 2 * math.pi * b.freq / sampleRate;
  final alpha = math.sin(w) / (2 * bandQ), c = math.cos(w);
  final a0 = 1 + alpha / a;
  return ((1 + alpha * a) / a0, -2 * c / a0, (1 - alpha * a) / a0, -2 * c / a0, (1 - alpha / a) / a0);
}

/// The equalizer's total gain in dB at [hz]: the curve the chart draws, from the same filters the synth runs.
double responseDb(List<Band> bands, double hz) {
  var db = 0.0;
  final w = 2 * math.pi * hz / sampleRate;
  final c1 = math.cos(w), s1 = math.sin(w), c2 = math.cos(2 * w), s2 = math.sin(2 * w);
  for (final b in bands) {
    final (b0, b1, b2, a1, a2) = peaking(b);
    final nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2);
    final dr = 1 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2);
    db += 10 * math.log((nr * nr + ni * ni) / (dr * dr + di * di)) / math.ln10;
  }
  return db;
}

/// Loudness per log-spaced band from [lo] to [hi] Hz, 0-1 (−84..0 dB), of [count] bins: one Hann-windowed FFT
/// of 2048 samples from [at], or the average of [windows] FFTs spread over the whole sound when [at] is null.
Float32List spectrum(Float32List x, int count, {int? at, int windows = 12, double lo = 30, double hi = 16000}) {
  const n = 2048;
  final out = Float32List(count);
  if (x.length < n) return out;
  final starts = at != null
      ? [at.clamp(0, x.length - n)]
      : [for (var k = 0; k < windows; k++) ((x.length - n) * (k + .5) / windows).floor()];
  final re = Float64List(n), im = Float64List(n), pow = Float64List(n ~/ 2);
  for (final st in starts) {
    for (var i = 0; i < n; i++) {
      re[i] = x[st + i] * (.5 - .5 * math.cos(2 * math.pi * i / (n - 1)));
      im[i] = 0;
    }
    _fft(re, im);
    for (var k = 0; k < n ~/ 2; k++) {
      pow[k] += re[k] * re[k] + im[k] * im[k];
    }
  }
  for (var b = 0; b < count; b++) {
    final f0 = lo * math.pow(hi / lo, b / count), f1 = lo * math.pow(hi / lo, (b + 1) / count);
    final k0 = (f0 / sampleRate * n).floor(), k1 = math.max(k0 + 1, (f1 / sampleRate * n).ceil());
    var m = 0.0;
    for (var k = k0; k < k1 && k < n ~/ 2; k++) {
      if (pow[k] > m) m = pow[k];
    }
    final amp = math.sqrt(m / starts.length) / (n / 4); // a full-scale sine reads ~1
    final db = amp > 0 ? 20 * math.log(amp) / math.ln10 : -120;
    out[b] = ((db + 84) / 84).clamp(0.0, 1.0);
  }
  return out;
}

/// In-place radix-2 FFT.
void _fft(Float64List re, Float64List im) {
  final n = re.length;
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i], ti = im[i];
      re[i] = re[j];
      im[i] = im[j];
      re[j] = tr;
      im[j] = ti;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * math.pi / len, wr = math.cos(ang), wi = math.sin(ang);
    for (var i = 0; i < n; i += len) {
      var cr = 1.0, ci = 0.0;
      for (var k = 0; k < len ~/ 2; k++) {
        final a = i + k, b = a + len ~/ 2;
        final xr = re[b] * cr - im[b] * ci, xi = re[b] * ci + im[b] * cr;
        re[b] = re[a] - xr;
        im[b] = im[a] - xi;
        re[a] += xr;
        im[a] += xi;
        final t = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = t;
      }
    }
  }
}

/// A delay line read at a fractional position (linear interpolation), so modulated lengths glide.
class _Line {
  _Line(int len) : buf = Float64List(math.max(2, len));
  final Float64List buf;
  int w = 0;
  void write(double v) {
    buf[w] = v;
    if (++w == buf.length) w = 0;
  }

  /// The sample written [d] samples ago (1 <= d < length - 1).
  double read(double d) {
    final n = buf.length;
    var pos = w - 1 - d;
    if (pos < 0) pos += n;
    final f = pos.toInt();
    final t = pos - f;
    final a = buf[f], b = buf[f + 1 == n ? 0 : f + 1];
    return a + (b - a) * t;
  }
}

class _Allpass {
  _Allpass(int len, this.g) : buf = Float64List(math.max(1, len));
  final Float64List buf;
  final double g;
  int p = 0;
  double tick(double x) {
    final b = buf[p];
    final v = x + b * g;
    buf[p] = v;
    if (++p == buf.length) p = 0;
    return b - v * g;
  }
}

class _OnePole {
  _OnePole(double hz) : a = 1 - math.exp(-2 * math.pi * hz / sampleRate);
  final double a;
  double y = 0;
  double low(double x) => y += (x - y) * a;
}

/// A sine LFO by rotation: no trig call per sample.
class _Osc {
  _Osc(double hz, [double phase = 0])
    : c = math.cos(2 * math.pi * hz / sampleRate),
      s = math.sin(2 * math.pi * hz / sampleRate),
      x = math.cos(phase),
      y = math.sin(phase);
  final double c, s;
  double x, y;
  double next() {
    final nx = x * c - y * s;
    y = x * s + y * c;
    x = nx;
    return y;
  }
}

/// Max |x(i)| per bucket for [length] samples read through [at] (parts of several buffers, no copy).
Float32List peaksBy(int length, double Function(int) at, int count) {
  final out = Float32List(count);
  if (length <= 0) return out;
  final per = length / count;
  for (var b = 0; b < count; b++) {
    final to = math.min(length, ((b + 1) * per).floor());
    var m = 0.0;
    for (var i = (b * per).floor(); i < to; i += 4) {
      final v = at(i).abs();
      if (v > m) m = v;
    }
    out[b] = m;
  }
  return out;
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

/// Mono 16-bit PCM WAV bytes, with TPDF dither: quiet reverb tails fade into a soft hiss far below hearing instead
/// of the gritty steps plain rounding leaves at a few bits.
Uint8List wav(Float32List x) {
  final rnd = math.Random(1);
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
    final dither = rnd.nextDouble() - rnd.nextDouble(); // ±1 LSB, triangular
    b.setInt16(44 + i * 2, (x[i] * 32767 + dither).round().clamp(-32768, 32767), Endian.little);
  }
  return b.buffer.asUint8List();
}
