/// Everything drawn: wave glyphs, the signal humps you drag, the echo timeline, the rendered sound, the countdown ring.
/// Each is a CustomPainter in its own RepaintBoundary; drags repaint only the painter (ValueNotifier), and data
/// changes lerp old to new so nothing snaps.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/model.dart';
import 'theme.dart';

final _line = Paint()
  ..color = C.primary
  ..style = PaintingStyle.stroke
  ..strokeWidth = 1.6
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
final _glowLine = Paint()
  ..color = C.primary.withValues(alpha: .35)
  ..style = PaintingStyle.stroke
  ..strokeWidth = 4
  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
final _fill = Paint()..color = C.primary.withValues(alpha: .10);
final _hair = Paint()
  ..color = C.border
  ..strokeWidth = 1;

/// The swell of one signal at t (0..1): sin² up, cos² down — the same curve the synth plays.
double swellAt(double t, double swell) {
  if (t <= 0 || t >= 1) return 0;
  if (t < swell) return math.pow(math.sin(math.pi / 2 * t / swell), 2).toDouble();
  return math.pow(math.cos(math.pi / 2 * (t - swell) / (1 - swell)), 2).toDouble();
}

/// One hump (a signal) from x0 to x1, height h above baseline y.
Path hump(double x0, double x1, double y, double h, double swell, {int steps = 40}) {
  final p = Path()..moveTo(x0, y);
  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    p.lineTo(x0 + (x1 - x0) * t, y - h * swellAt(t, swell));
  }
  return p;
}

// ---------------------------------------------------------------- small glyphs for tiles

/// Draws a waveform's shape (two periods), the way the synth makes it.
class WaveGlyph extends StatelessWidget {
  const WaveGlyph(this.wave, {super.key, this.color = C.primary, this.width = 44, this.height = 24});
  final Wave wave;
  final Color color;
  final double width, height;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _WaveGlyphPainter(wave, color));
}

double waveSample(Wave w, double t) => switch (w) {
  Wave.sine => math.sin(t),
  Wave.triangle => (math.sin(t) - math.sin(3 * t) / 9 + math.sin(5 * t) / 25) * .81 / .9,
  Wave.bell => math.sin(t) * .62 + math.sin(t * 2) * .25 + math.sin(t * 3.01) * .13,
  Wave.pad => (math.sin(t * .9) + math.sin(t * 1.1) + .35 * math.sin(t * 2)) / 2.35,
};

class _WaveGlyphPainter extends CustomPainter {
  _WaveGlyphPainter(this.wave, this.color);
  final Wave wave;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final p = Path();
    for (var i = 0; i <= 48; i++) {
      final x = i / 48;
      final y = s.height / 2 - waveSample(wave, x * 4 * math.pi) * s.height * .42;
      i == 0 ? p.moveTo(x * s.width, y) : p.lineTo(x * s.width, y);
    }
    c.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WaveGlyphPainter o) => o.wave != wave || o.color != color;
}

/// A pattern in miniature: its humps, then smaller groups for the echoes.
class PatternGlyph extends StatelessWidget {
  const PatternGlyph(this.p, {super.key, this.color = C.primary, this.width = 56, this.height = 24});
  final Pattern p;
  final Color color;
  final double width, height;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _PatternGlyphPainter(p, color));
}

class _PatternGlyphPainter extends CustomPainter {
  _PatternGlyphPainter(this.p, this.color);
  final Pattern p;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final groups = 1 + p.echoes.length;
    final gw = s.width / (groups + (groups - 1) * .35);
    final maxG = p.gains.reduce(math.max);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (var g = 0; g < groups; g++) {
      final scale = g == 0 ? 1.0 : p.echoes[g - 1].gain;
      final x0 = g * gw * 1.35;
      final n = p.gains.length;
      final w = gw / n;
      for (var i = 0; i < n; i++) {
        final h = (s.height - 2) * (p.gains[i] / maxG) * scale;
        c.drawPath(hump(x0 + i * w, x0 + (i + 1) * w - 1, s.height - 1, h, .5, steps: 12), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PatternGlyphPainter o) => o.p != p || o.color != color;
}

/// A sound preset in miniature: its wave under its swell, the pitch as the density of the wave, the reverb as a tail.
class SoundGlyph extends StatelessWidget {
  const SoundGlyph(this.s, {super.key, this.color = C.primary, this.width = 56, this.height = 24});
  final Sound s;
  final Color color;
  final double width, height;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _SoundGlyphPainter(s, color));
}

class _SoundGlyphPainter extends CustomPainter {
  _SoundGlyphPainter(this.s, this.color);
  final Sound s;
  final Color color;
  @override
  void paint(Canvas c, Size size) {
    final tail = .15 + .5 * s.reverbMix;
    final body = size.width / (1 + tail);
    final cycles = 3 + (s.freq - 110) / 770 * 9;
    final mid = size.height / 2;
    final path = Path();
    const steps = 120;
    for (var i = 0; i <= steps; i++) {
      final x = i / steps * size.width;
      final t = x / body;
      final env = t < 1 ? swellAt(t, s.swell) : (s.reverbMix * .35 * math.exp(-(t - 1) * 6));
      final y = mid - waveSample(s.wave, t * cycles * 2 * math.pi) * env * (size.height / 2 - 1) * (.4 + .6 * s.volume);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    c.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SoundGlyphPainter o) => o.s != s || o.color != color;
}

// ---------------------------------------------------------------- live: the oscilloscope and the timeline

/// The wave at this very moment of playback (30 ms of real samples), on its true loudness: you see it swell.
class Scope extends StatelessWidget {
  const Scope({super.key, required this.samples, required this.position, this.height = 72});
  final Float32List? samples;
  final ValueListenable<double?> position; // seconds, null when stopped
  final double height;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _ScopePainter(samples, position)),
    ),
  );
}

class _ScopePainter extends CustomPainter {
  _ScopePainter(this.samples, this.position) : super(repaint: position);
  final Float32List? samples;
  final ValueListenable<double?> position;
  @override
  void paint(Canvas c, Size s) {
    final mid = s.height / 2;
    final pos = position.value;
    final x = samples;
    if (pos == null || x == null || x.isEmpty) {
      c.drawLine(Offset(0, mid), Offset(s.width, mid), _hair);
      return;
    }
    const window = 0.03 * sampleRateForDrawing;
    final start = (pos * sampleRateForDrawing).floor().clamp(0, math.max(0, x.length - window.toInt() - 1));
    final path = Path();
    const n = 160;
    for (var i = 0; i <= n; i++) {
      final v = x[(start + i / n * window).floor().clamp(0, x.length - 1)];
      final px = i / n * s.width, py = mid - v * (mid - 2);
      i == 0 ? path.moveTo(px, py) : path.lineTo(px, py);
    }
    c.drawPath(path, _glowLine);
    c.drawPath(path, _line);
  }

  @override
  bool shouldRepaint(_ScopePainter o) => o.samples != samples;
}

/// Must match `synth.sampleRate`; kept here so the UI library does not import the synth.
const sampleRateForDrawing = 24000;

/// The whole render as an envelope (true loudness, top = full scale) with the playhead gliding over it.
class Timeline extends StatelessWidget {
  const Timeline({super.key, required this.peaks, required this.seconds, required this.position, this.height = 96});
  final Float32List? peaks;
  final double seconds;
  final ValueListenable<double?> position;
  final double height;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: 1),
      duration: kBase,
      key: ValueKey(peaks),
      builder: (context, t, _) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _TimelinePainter(peaks, seconds, position, t)),
      ),
    ),
  );
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter(this.peaks, this.seconds, this.position, this.t) : super(repaint: position);
  final Float32List? peaks;
  final double seconds, t;
  final ValueListenable<double?> position;
  @override
  void paint(Canvas c, Size s) {
    final mid = s.height / 2;
    c.drawLine(Offset(0, mid), Offset(s.width, mid), _hair);
    final pk = peaks;
    if (pk == null || pk.isEmpty) return;
    final top = Path()..moveTo(0, mid);
    final bottom = Path()..moveTo(0, mid);
    for (var i = 0; i < pk.length; i++) {
      final x = i / (pk.length - 1) * s.width;
      final h = pk[i].clamp(0.0, 1.0) * (mid - 2) * t;
      top.lineTo(x, mid - h);
      bottom.lineTo(x, mid + h);
    }
    c.drawPath(Path.from(top)..lineTo(s.width, mid), _fill);
    c.drawPath(Path.from(bottom)..lineTo(s.width, mid), _fill);
    c.drawPath(top, _line);
    final pos = position.value;
    if (pos != null && seconds > 0) {
      final x = (pos / seconds).clamp(0.0, 1.0) * s.width;
      c.drawLine(Offset(x, 0), Offset(x, s.height), _glowLine);
      c.drawLine(
        Offset(x, 0),
        Offset(x, s.height),
        Paint()
          ..color = C.primary
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter o) => o.peaks != peaks || o.t != t || o.seconds != seconds;
}

// ---------------------------------------------------------------- the signals you drag

/// The pattern's signals as humps on a real loudness scale (top = full volume). Drag a hump up or down.
class PatternChart extends StatefulWidget {
  const PatternChart({
    super.key,
    this.peaks,
    this.tail = 0,
    this.volume = 1,
    this.position,
    required this.gains,
    required this.gap,
    required this.length,
    required this.swell,
    required this.onChanged,
    this.height = 180,
  });
  final List<double> gains;
  final Float32List? peaks; // the real rendered sound (with reverb and delay), drawn behind the humps
  final double tail; // seconds of sound after the last signal (reverb, delay)
  final double volume; // the sound's volume: peaks are drawn on the rhythm's own 0-100 % scale
  final ValueListenable<double?>? position; // playback position in seconds, null when stopped
  final double gap, length, swell, height;
  final ValueChanged<List<double>> onChanged;
  @override
  State<PatternChart> createState() => _PatternChartState();
}

class _PatternChartState extends State<PatternChart> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: kBase);
  late List<double> _from = widget.gains, _to = widget.gains;
  late double _nFrom = widget.gains.length.toDouble(), _gapFrom = widget.gap;
  final _drag = ValueNotifier<(int, double)?>(null); // index, gain while dragging

  @override
  void initState() {
    super.initState();
    _a.value = 1;
  }

  @override
  void didUpdateWidget(PatternChart old) {
    super.didUpdateWidget(old);
    if (!_same(old.gains, widget.gains) || old.gap != widget.gap || old.length != widget.length || old.swell != widget.swell) {
      _from = _gainsAt();
      _nFrom = _n();
      _gapFrom = _gap();
      _to = widget.gains;
      _a.forward(from: 0);
    }
  }

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  double get _t => kIn.transform(_a.value);
  double _n() => ui.lerpDouble(_nFrom, widget.gains.length.toDouble(), _t)!;
  double _gap() => ui.lerpDouble(_gapFrom, widget.gap, _t)!;
  List<double> _gainsAt() {
    final len = math.max(_from.length, _to.length);
    return [for (var i = 0; i < len; i++) ui.lerpDouble(i < _from.length ? _from[i] : 0, i < _to.length ? _to[i] : 0, _t)!];
  }

  // layout: signal i spans [i*(len+gap), i*(len+gap)+len] seconds, scaled to the width
  (double, double) _span(int i, double width) {
    final total = _total();
    final gap = _gap(), len = widget.length;
    final x0 = i * (len + gap) / total * width;
    return (x0, x0 + len / total * width);
  }

  double _total() {
    final n = _n();
    return math.max(.001, n * widget.length + math.max(0, n - 1) * _gap() + widget.tail);
  }

  int? _hit(double x, double width) {
    for (var i = 0; i < widget.gains.length; i++) {
      final (a, b) = _span(i, width);
      final pad = (b - a) * .15;
      if (x >= a - pad && x <= b + pad) return i;
    }
    return null;
  }

  double _gainFromY(double y) => (1 - (y - 16) / (widget.height - 40)).clamp(.02, 1.0);

  void _start(Offset p, double w) {
    final i = _hit(p.dx, w);
    if (i == null) return;
    HapticFeedback.selectionClick();
    _drag.value = (i, _gainFromY(p.dy));
  }

  void _update(Offset p) {
    final d = _drag.value;
    if (d == null) return;
    final g = (_gainFromY(p.dy) * 100).round() / 100;
    if (g != d.$2 && (g * 100).round() % 10 == 0) HapticFeedback.selectionClick();
    _drag.value = (d.$1, g);
  }

  void _end() {
    final d = _drag.value;
    if (d == null) return;
    final next = [...widget.gains]..[d.$1] = d.$2;
    _from = next;
    _to = next;
    _drag.value = null;
    widget.onChanged(next);
  }

  @override
  void dispose() {
    _a.dispose();
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (e) => _start(e.localPosition, w),
          onVerticalDragUpdate: (e) => _update(e.localPosition),
          onVerticalDragEnd: (_) => _end(),
          onVerticalDragCancel: _end,
          onTapDown: (e) => _start(e.localPosition, w),
          onTapUp: (e) {
            _update(e.localPosition);
            _end();
          },
          child: SizedBox(
            height: widget.height,
            width: w,
            child: CustomPaint(painter: _PatternPainter(this)),
          ),
        );
      },
    ),
  );
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.s) : super(repaint: Listenable.merge([s._a, s._drag, s.widget.position]));
  final _PatternChartState s;

  @override
  void paint(Canvas c, Size size) {
    final base = size.height - 24;
    final hMax = size.height - 40;
    // quiet guides: full volume and half volume
    final guide = Paint()
      ..color = C.border
      ..strokeWidth = 1;
    for (final g in [1.0, .5]) {
      final y = base - hMax * g;
      for (var x = 0.0; x < size.width; x += 8) {
        c.drawLine(Offset(x, y), Offset(x + 3, y), guide);
      }
    }
    c.drawLine(Offset(0, base), Offset(size.width, base), _hair);
    _label(c, '100%', Offset(size.width, base - hMax - 2), right: true);

    final pk = s.widget.peaks;
    if (pk != null && pk.isNotEmpty) {
      // the real sound on the same loudness axis; it spans the whole timeline including the tail
      final area = Path()..moveTo(0, base);
      for (var i = 0; i < pk.length; i++) {
        area.lineTo(i / (pk.length - 1) * size.width, base - hMax * (pk[i] / s.widget.volume).clamp(0, 1));
      }
      area
        ..lineTo(size.width, base)
        ..close();
      c.drawPath(area, Paint()..color = C.primary.withValues(alpha: .07));
    }
    final pos = s.widget.position?.value;
    if (pos != null) {
      final x = (pos / s._total()).clamp(0.0, 1.0) * size.width;
      c.drawLine(Offset(x, 4), Offset(x, base), _glowLine);
      c.drawLine(
        Offset(x, 4),
        Offset(x, base),
        Paint()
          ..color = C.primary
          ..strokeWidth = 1.5,
      );
    }
    final gains = s._gainsAt();
    final drag = s._drag.value;
    for (var i = 0; i < gains.length; i++) {
      final g = drag != null && drag.$1 == i ? drag.$2 : gains[i];
      final (x0, x1) = s._span(i, size.width);
      if (x1 - x0 < 1) continue;
      final p = hump(x0, x1, base, hMax * g, s.widget.swell);
      c.drawPath(Path.from(p)..close(), _fill);
      final active = drag?.$1 == i;
      if (active) c.drawPath(p, _glowLine);
      c.drawPath(p, _line..color = C.primary.withValues(alpha: active ? 1 : .85));
      _line.color = C.primary;
      if (i < s.widget.gains.length) {
        _label(c, '${(g * 100).round()}%', Offset((x0 + x1) / 2, base + 6), center: true, bright: active);
      }
    }
  }

  void _label(Canvas c, String t, Offset at, {bool center = false, bool right = false, bool bright = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(fontSize: 11, color: bright ? C.primary : C.muted, fontFeatures: tabular),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = center ? at.dx - tp.width / 2 : (right ? at.dx - tp.width : at.dx);
    tp.paint(c, Offset(dx, at.dy - (right ? tp.height : 0)));
  }

  @override
  bool shouldRepaint(_PatternPainter o) => true;
}

// ---------------------------------------------------------------- echoes on a timeline

/// The alarm at 0 and its echoes later, each a smaller copy of the pattern. Drag an echo: sideways = when, up/down = how loud.
class EchoChart extends StatefulWidget {
  const EchoChart({super.key, required this.pattern, required this.onChanged, this.height = 130});
  final Pattern pattern;
  final ValueChanged<List<Echo>> onChanged;
  final double height;
  @override
  State<EchoChart> createState() => _EchoChartState();
}

class _EchoChartState extends State<EchoChart> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: kBase);
  final _drag = ValueNotifier<(int, Echo)?>(null);
  late List<Echo> _from = widget.pattern.echoes;
  late double _spanFrom = _spanOf(widget.pattern.echoes);

  static double _spanOf(List<Echo> e) =>
      (math.max(60, (e.isEmpty ? 0 : e.map((x) => x.afterMin).reduce(math.max)) + 20) / 10).ceil() * 10.0;

  @override
  void initState() {
    super.initState();
    _a.value = 1;
  }

  @override
  void didUpdateWidget(EchoChart old) {
    super.didUpdateWidget(old);
    if (old.pattern.echoes != widget.pattern.echoes) {
      _from = _echoesAt();
      _spanFrom = _span();
      _a.forward(from: 0);
    }
  }

  double get _t => kIn.transform(_a.value);
  double _span() => ui.lerpDouble(_spanFrom, _spanOf(widget.pattern.echoes), _t)!;
  List<Echo> _echoesAt() {
    final to = widget.pattern.echoes;
    return [
      for (var i = 0; i < to.length; i++)
        i < _from.length
            ? Echo(
                ui.lerpDouble(_from[i].afterMin.toDouble(), to[i].afterMin.toDouble(), _t)!.round(),
                ui.lerpDouble(_from[i].gain, to[i].gain, _t)!,
              )
            : Echo(to[i].afterMin, to[i].gain * _t),
    ];
  }

  static const _pad = 12.0, _groupW = 34.0;
  double _x(double min, double w) => _pad + min / _span() * (w - _pad * 2 - _groupW);

  void _start(Offset p, double w) {
    final echoes = widget.pattern.echoes;
    for (var i = 0; i < echoes.length; i++) {
      final x = _x(echoes[i].afterMin.toDouble(), w);
      if (p.dx >= x - 12 && p.dx <= x + _groupW + 12) {
        HapticFeedback.selectionClick();
        _drag.value = (i, echoes[i]);
        return;
      }
    }
  }

  void _update(Offset p, double w) {
    final d = _drag.value;
    if (d == null) return;
    final span = _spanOf(widget.pattern.echoes);
    final min = (((p.dx - _groupW / 2 - _pad) / (w - _pad * 2 - _groupW) * span) / 5).round() * 5;
    final gain = ((1 - (p.dy - 12) / (widget.height - 40)) * 20).round() / 20;
    final e = Echo(min.clamp(5, 240), gain.clamp(.1, 1.0));
    if (e.afterMin != d.$2.afterMin || e.gain != d.$2.gain) HapticFeedback.selectionClick();
    _drag.value = (d.$1, e);
  }

  void _end() {
    final d = _drag.value;
    if (d == null) return;
    final next = [...widget.pattern.echoes]..[d.$1] = d.$2;
    next.sort((a, b) => a.afterMin.compareTo(b.afterMin));
    _from = next;
    _spanFrom = _spanOf(next);
    _drag.value = null;
    widget.onChanged(next);
  }

  @override
  void dispose() {
    _a.dispose();
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (e) => _start(e.localPosition, w),
          onPanUpdate: (e) => _update(e.localPosition, w),
          onPanEnd: (_) => _end(),
          onPanCancel: _end,
          child: SizedBox(
            height: widget.height,
            width: w,
            child: CustomPaint(painter: _EchoPainter(this)),
          ),
        );
      },
    ),
  );
}

class _EchoPainter extends CustomPainter {
  _EchoPainter(this.s) : super(repaint: Listenable.merge([s._a, s._drag]));
  final _EchoChartState s;

  @override
  void paint(Canvas c, Size size) {
    final base = size.height - 24;
    final hMax = size.height - 40;
    c.drawLine(Offset(0, base), Offset(size.width, base), _hair);
    final p = s.widget.pattern;
    final maxG = p.gains.reduce(math.max);
    final drag = s._drag.value;
    final echoes = s._echoesAt();

    void group(double min, double scale, String label, {bool active = false, bool echo = false}) {
      final x0 = s._x(min, size.width);
      final n = p.gains.length;
      final w = _EchoChartState._groupW / n;
      for (var i = 0; i < n; i++) {
        final path = hump(x0 + i * w, x0 + (i + 1) * w - 1, base, hMax * p.gains[i] / maxG * scale, .5, steps: 16);
        c.drawPath(Path.from(path)..close(), _fill);
        if (active) c.drawPath(path, _glowLine);
        c.drawPath(path, _line..color = C.primary.withValues(alpha: echo && !active ? .7 : 1));
      }
      _line.color = C.primary;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(fontSize: 11, color: active ? C.primary : C.muted, fontFeatures: tabular),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(x0 + _EchoChartState._groupW / 2 - tp.width / 2, base + 6));
    }

    group(0, 1, 'budzik');
    for (var i = 0; i < echoes.length; i++) {
      final e = drag != null && drag.$1 == i ? drag.$2 : echoes[i];
      group(e.afterMin.toDouble(), e.gain, '+${e.afterMin} min', active: drag?.$1 == i, echo: true);
    }
  }

  @override
  bool shouldRepaint(_EchoPainter o) => true;
}

// ---------------------------------------------------------------- the day dial

/// One alarm on the dial.
typedef DialMark = ({DateTime at, bool on});

/// A 24-hour dial, midnight on top: "now" as a small sun or moon, every alarm as a dot (white = on, grey = off),
/// and a glowing line from now to the next ring. The line grows when an alarm is armed.
class DayDial extends StatelessWidget {
  const DayDial({super.key, required this.now, required this.marks, this.next, required this.child});
  final DateTime now;
  final List<DialMark> marks;
  final DateTime? next;
  final Widget child;

  static double hoursOf(DateTime t) => t.hour + t.minute / 60 + t.second / 3600;

  @override
  Widget build(BuildContext context) {
    final sweep = next == null ? 0.0 : (next!.difference(now).inSeconds / 3600 / 24).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: sweep),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOutCubic,
      builder: (context, f, ch) => RepaintBoundary(
        child: CustomPaint(painter: _DialPainter(hoursOf(now), f, marks), child: ch),
      ),
      child: child,
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.nowH, this.sweep, this.marks);
  final double nowH, sweep; // hours since midnight; share of the day to the next ring
  final List<DialMark> marks;

  static double _angle(double hours) => hours / 24 * 2 * math.pi - math.pi / 2;

  @override
  void paint(Canvas c, Size s) {
    final r = math.min(s.width, s.height) / 2 - 14;
    final o = s.center(Offset.zero);
    Offset at(double hours, double radius) => o + Offset(math.cos(_angle(hours)), math.sin(_angle(hours))) * radius;

    final track = Paint()
      ..color = C.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    c.drawCircle(o, r, track);
    final tick = Paint()
      ..color = C.faint
      ..strokeWidth = 1;
    for (var h = 0; h < 24; h++) {
      c.drawLine(at(h.toDouble(), r - 5), at(h.toDouble(), r - (h % 6 == 0 ? 12 : 8)), tick);
    }
    for (final h in [0, 6, 12, 18]) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$h',
          style: const TextStyle(fontSize: 10, color: C.faint, fontFeatures: tabular),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, at(h.toDouble(), r - 22) - Offset(tp.width / 2, tp.height / 2));
    }

    // the way to the next ring
    if (sweep > .001) {
      final rect = Rect.fromCircle(center: o, radius: r);
      final start = _angle(nowH), len = sweep * 2 * math.pi;
      c.drawArc(
        rect,
        start,
        len,
        false,
        Paint()
          ..color = C.primary.withValues(alpha: .3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      c.drawArc(
        rect,
        start,
        len,
        false,
        Paint()
          ..color = C.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }

    // every alarm: grey when off, white when on, the next one bigger with a halo
    for (final m in marks.where((m) => !m.on)) {
      c.drawCircle(at(DayDial.hoursOf(m.at), r), 4, Paint()..color = C.muted);
    }
    for (final m in marks.where((m) => m.on)) {
      final p = at(DayDial.hoursOf(m.at), r);
      c.drawCircle(
        p,
        8,
        Paint()
          ..color = C.primary.withValues(alpha: .3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      c.drawCircle(p, 4.5, Paint()..color = C.primary);
    }

    // now: a moon at night, a sun by day, on a dark disc so the line passes under it
    final p = at(nowH, r);
    c.drawCircle(p, 13, Paint()..color = C.bg);
    c.drawCircle(p, 13, track);
    final icon = nowH >= 6 && nowH < 20 ? Icons.wb_sunny_outlined : Icons.nightlight_outlined;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontSize: 16, fontFamily: icon.fontFamily, package: icon.fontPackage, color: C.text),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_DialPainter o) => o.nowH != nowH || o.sweep != sweep || o.marks != marks;
}
