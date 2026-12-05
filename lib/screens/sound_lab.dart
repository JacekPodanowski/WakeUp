import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/model.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../core/synth.dart' as synth;
import '../ui/charts.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';

/// The library of the user's saved presets: sounds and rhythms, each drawn from its own settings.
/// An alarm picks one of each. Tap a card to edit it (it plays in a loop), "+" makes a new one.
class SoundLab extends StatefulWidget {
  const SoundLab({super.key, required this.store});
  final Store store;
  @override
  State<SoundLab> createState() => _SoundLabState();
}

class _SoundLabState extends State<SoundLab> {
  final _pages = PageController();
  final _page = ValueNotifier(0.0);
  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    _pages.addListener(() => _page.value = _pages.page ?? 0);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _open(Widget editor) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => editor));

  bool _picking = false;
  String? _pickError;

  /// "Z pliku": the system file picker opens at once; a picked file becomes a new sound and its editor opens.
  Future<void> _addSample() async {
    if (_picking || !store.native) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    Sound? made;
    try {
      made = await store.importSample(
        Sound(id: Store.newId(), name: Store.freeName('Dźwięk', store.sounds.map((x) => x.name))),
      );
    } catch (e) {
      debugPrint('[lab] sample import failed: $e');
      _pickError = 'Nie udało się odczytać pliku';
    }
    if (!mounted) return;
    setState(() => _picking = false);
    if (made != null) _open(SoundEditor(store: store, id: made.id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 20, 8),
              child: Row(
                children: [
                  IconBtn(Icons.arrow_back_rounded, label: 'Wróć', onTap: () => Navigator.of(context).maybePop()),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _page,
                      builder: (context, p, _) => Segmented(
                        options: const [(Icons.graphic_eq_rounded, 'Dźwięki'), (Icons.bar_chart_rounded, 'Rytmy')],
                        position: p,
                        onPick: (i) => _pages.animateToPage(i, duration: kBase, curve: kIn),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                children: [
                  _Library(
                    title: 'Zapisane dźwięki',
                    hint: 'Brzmienie sygnału. Wybierasz je przy budziku, ★ to domyślny.',
                    error: _pickError,
                    adds: [
                      (
                        Icons.add_rounded,
                        'Nowy dźwięk',
                        false,
                        () {
                          final s = Sound(
                            id: Store.newId(),
                            name: Store.freeName('Dźwięk', store.sounds.map((x) => x.name)),
                          );
                          store.putSound(s);
                          _open(SoundEditor(store: store, id: s.id));
                        },
                      ),
                      (Icons.audio_file_outlined, 'Z pliku', _picking, _addSample),
                    ],
                    items: [
                      for (final s in store.sounds)
                        (
                          s.id,
                          s.name,
                          s.wave == Wave.sample ? 'Sampel' : '${s.freq.round()} Hz · ${fmt(s.length)} s',
                          SoundGlyph(s, width: 72, height: 32),
                        ),
                    ],
                    onOpen: (id) => _open(SoundEditor(store: store, id: id)),
                    onStar: store.makeDefaultSound,
                  ),
                  _Library(
                    title: 'Zapisane rytmy',
                    hint: 'Ile sygnałów, jak głośno, czy wraca echem. ★ to domyślny.',
                    adds: [
                      (
                        Icons.add_rounded,
                        'Nowy rytm',
                        false,
                        () {
                          final p = Pattern(
                            id: Store.newId(),
                            name: Store.freeName('Rytm', store.patterns.map((x) => x.name)),
                          );
                          store.putPattern(p);
                          _open(PatternEditor(store: store, id: p.id));
                        },
                      ),
                    ],
                    items: [
                      for (final p in store.patterns)
                        (
                          p.id,
                          p.name,
                          '${plural(p.gains.length, 'sygnał', 'sygnały', 'sygnałów')}${p.echoes.isEmpty ? '' : ' · echo ${p.echoes.length}×'}',
                          PatternGlyph(p, width: 72, height: 28),
                        ),
                    ],
                    onOpen: (id) => _open(PatternEditor(store: store, id: id)),
                    onStar: store.makeDefaultPattern,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Library extends StatelessWidget {
  const _Library({
    required this.title,
    required this.hint,
    required this.adds,
    required this.items,
    required this.onOpen,
    required this.onStar,
    this.error,
  });
  final String title, hint;
  final String? error; // the last add failed: said under the add buttons
  final List<(String, String, String, Widget)> items;
  final ValueChanged<String> onOpen;
  final List<(IconData, String, bool, VoidCallback)> adds; // icon, label, busy, action
  final ValueChanged<String> onStar; // makes it the default: moves it to the front

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
    children: [
      Text(title, style: T.title),
      const SizedBox(height: 4),
      Text(hint, style: T.small),
      const SizedBox(height: 16),
      for (final (i, (id, name, info, glyph)) in items.indexed)
        Padding(
          key: ValueKey(id),
          padding: const EdgeInsets.only(bottom: 10),
          child: Press(
            onTap: () => onOpen(id),
            child: Container(
              height: 72,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: C.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: C.border),
              ),
              child: Row(
                children: [
                  glyph,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: T.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(info, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  IconBtn(
                    i == 0 ? Icons.star_rounded : Icons.star_border_rounded,
                    label: i == 0 ? 'Domyślny' : 'Ustaw jako domyślny',
                    color: i == 0 ? C.primary : C.faint,
                    onTap: () => onStar(id),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: C.muted),
                ],
              ),
            ),
          ),
        ),
      // the ghosts of the next card
      Row(
        children: [
          for (final (i, (icon, label, busy, onTap)) in adds.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Press(
                onTap: busy ? null : onTap,
                child: Container(
                  height: 56,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: C.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedSwitcher(
                        duration: kFast,
                        child: busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: C.muted),
                              )
                            : Icon(icon, color: C.muted, size: 20),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label, style: const TextStyle(color: C.muted, fontSize: 15)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      Reveal(
        error != null,
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              const Icon(Icons.error_outline_rounded, size: 18, color: C.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(error ?? '', style: T.small.copyWith(color: C.warning)),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Seconds to one decimal, Polish comma: 5,2.
String fmt1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

String fmt(double v) => (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1)).replaceAll('.', ',');

// ======================================================================== the live preview

/// An editor that plays what it edits in a loop and draws it live: every change re-renders off the UI isolate
/// and the loop continues from the same moment with the new sound.
mixin _Live<W extends StatefulWidget> on State<W>, SingleTickerProviderStateMixin<W> {
  Store get store;
  Sound get liveSound;
  Pattern? get livePattern;

  final position = ValueNotifier<double?>(null);
  synth.Render? _render;
  synth.Render? get render => _render;
  set render(synth.Render? r) => liveRender.value = _render = r;

  /// For a screen pushed over the editor (the equalizer): the render, live.
  final liveRender = ValueNotifier<synth.Render?>(null);
  late final Ticker _ticker = createTicker(_tick);
  final _clock = Stopwatch();
  double _offset = 0;
  bool loading = false;
  Timer? _debounce;
  int _gen = 0;

  bool get playing => _ticker.isActive;

  void startLive() {
    Native.playing.addListener(_onNative);
    _play();
  }

  void _onNative() {
    if (!Native.playing.value && playing) _stopped();
  }

  void _tick(Duration _) {
    final r = render;
    if (r == null || r.seconds <= 0) return;
    position.value = (_offset + _clock.elapsedMicroseconds / 1e6) % r.seconds;
  }

  Future<void> _play({double from = 0}) async {
    final gen = ++_gen;
    setState(() => loading = true);
    final r = await store.preview(liveSound, livePattern, true, (from * 1000).round());
    if (!mounted || gen != _gen) return;
    _offset = r.seconds > 0 ? from % r.seconds : 0;
    _clock
      ..reset()
      ..start();
    if (!_ticker.isActive && store.native) _ticker.start();
    setState(() {
      render = r;
      loading = false;
    });
  }

  void _stopped() {
    _ticker.stop();
    _clock.stop();
    position.value = null;
    if (mounted) setState(() {});
  }

  void togglePlay() {
    if (playing) {
      _gen++;
      Native.stop();
      _stopped();
    } else {
      _play();
    }
  }

  /// After every edit: the new sound, drawn and (when playing) heard from the same moment.
  void changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      if (playing) return _play(from: position.value ?? 0);
      final gen = ++_gen;
      final s = liveSound, p = livePattern;
      final sample = await store.sampleOf(s);
      final r = await store.offThread(() => synth.render(s, p, 200, sample));
      if (mounted && gen == _gen) setState(() => render = r);
    });
  }

  void stopLive() {
    _debounce?.cancel();
    liveRender.dispose();
    Native.playing.removeListener(_onNative);
    _ticker.dispose();
    if (Native.playing.value && store.native) Native.stop();
    store.flush();
  }

  Widget playButton() => Press(
    radius: 32,
    onTap: loading && !playing ? null : togglePlay,
    glowing: playing,
    child: Container(
      width: 64,
      height: 64,
      decoration: const BoxDecoration(color: C.primary, shape: BoxShape.circle),
      child: AnimatedSwitcher(
        duration: kFast,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: a,
          child: FadeTransition(opacity: a, child: c),
        ),
        child: loading && !playing
            ? const SizedBox(
                key: ValueKey('r'),
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: C.bg),
              )
            : Icon(
                playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                key: ValueKey(playing),
                color: C.bg,
                size: 32,
              ),
      ),
    ),
  );
}

/// The editor's head: back, the preset's name (edit it in place), delete.
class _Head extends StatefulWidget {
  const _Head({required this.name, required this.onName, this.onDelete});
  final String name;
  final ValueChanged<String> onName;
  final VoidCallback? onDelete;
  @override
  State<_Head> createState() => _HeadState();
}

class _HeadState extends State<_Head> {
  late final _c = TextEditingController(text: widget.name);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
    child: Row(
      children: [
        IconBtn(Icons.arrow_back_rounded, label: 'Wróć', onTap: () => Navigator.of(context).maybePop()),
        Expanded(
          child: TextField(
            controller: _c,
            maxLength: 24,
            style: T.title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              counterText: '',
              border: InputBorder.none,
              suffixIcon: Icon(Icons.edit_outlined, size: 16, color: C.faint),
            ),
            onChanged: (v) {
              if (v.trim().isNotEmpty) widget.onName(v.trim());
            },
          ),
        ),
        if (widget.onDelete != null)
          IconBtn(Icons.delete_outline_rounded, label: 'Usuń', color: C.muted, onTap: widget.onDelete),
      ],
    ),
  );
}

Widget _editorScaffold({required Widget head, required List<Widget> body, required Widget play}) => Scaffold(
  body: SafeArea(
    child: Stack(
      children: [
        Column(
          children: [
            head,
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: body),
            ),
          ],
        ),
        Positioned(right: 20, bottom: 20, child: play),
      ],
    ),
  ),
);

// ======================================================================== sound editor

class SoundEditor extends StatefulWidget {
  const SoundEditor({super.key, required this.store, required this.id});
  final Store store;
  final String id;
  @override
  State<SoundEditor> createState() => _SoundEditorState();
}

class _SoundEditorState extends State<SoundEditor> with SingleTickerProviderStateMixin, _Live {
  int? _alarmVol, _alarmMax;
  bool _importing = false;
  String? _importError;

  /// Picks an audio file and makes it this sound's voice; the loop then plays it.
  Future<void> _import() async {
    if (!store.native || _importing) return;
    setState(() {
      _importing = true;
      _importError = null;
    });
    try {
      if (await store.importSample(s) != null) changed();
    } catch (e) {
      _importError = 'Nie udało się odczytać pliku';
      debugPrint('[sound] import failed: $e');
    }
    if (mounted) setState(() => _importing = false);
  }

  @override
  Store get store => widget.store;
  Sound get s => store.sound(widget.id);
  @override
  Sound get liveSound => s;
  @override
  Pattern? get livePattern => null;

  @override
  void initState() {
    super.initState();
    startLive();
    _readVolume();
  }

  Future<void> _readVolume() async {
    if (!store.native) return;
    final st = await Native.status();
    if (mounted) {
      setState(() {
        _alarmVol = st.volume;
        _alarmMax = st.max;
      });
    }
  }

  @override
  void dispose() {
    stopLive();
    super.dispose();
  }

  void _put(Sound n) {
    store.putSound(n);
    changed();
  }

  /// The equalizer full screen, on its side. Pushed see-through, so this editor keeps playing and ticking under
  /// it and the spectrum stays live.
  void _openEq() {
    // the equalizer is tuned by ear: the sound always plays under it
    if (!playing && !loading) togglePlay();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: kBase,
        reverseTransitionDuration: kBase,
        pageBuilder: (_, _, _) =>
            EqScreen(store: store, id: widget.id, render: liveRender, position: position, onPut: _put),
        transitionsBuilder: (_, a, _, child) {
          final c = CurvedAnimation(parent: a, curve: kIn, reverseCurve: kOut);
          return FadeTransition(
            opacity: c,
            child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(c), child: child),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final s = this.s;
      return _editorScaffold(
        head: _Head(
          name: s.name,
          onName: (n) => store.putSound(s.copyWith(name: n)),
          onDelete: store.sounds.length > 1
              ? () {
                  store.removeSound(s.id);
                  Navigator.of(context).pop();
                }
              : null,
        ),
        play: playButton(),
        body: [
          Scope(samples: render?.samples, position: position),
          const SizedBox(height: 8),
          TrimTimeline(
            peaks: render?.view,
            seconds: render?.viewSeconds ?? 0,
            start: s.trimStart,
            end: s.trimEnd,
            position: position,
            onTrim: (a, b) => _put(s.copyWith(trimStart: a, trimEnd: () => b)),
          ),
          SizedBox(
            height: 40,
            child: Row(
              children: [
                const Icon(Icons.content_cut_rounded, size: 18, color: C.muted),
                const SizedBox(width: 8),
                const Text('Przycięcie', style: T.label),
                const Spacer(),
                Fade(
                  render == null
                      ? ''
                      : s.trimmed
                      ? '${fmt1(s.trimStart)}–${fmt1(s.trimEnd ?? render!.viewSeconds)} s'
                      : 'całość · ${fmt1(render!.viewSeconds)} s',
                  style: const TextStyle(color: C.primary, fontSize: 14, fontFeatures: tabular),
                ),
                AnimatedOpacity(
                  opacity: s.trimmed ? 1 : 0,
                  duration: kFast,
                  child: IgnorePointer(
                    ignoring: !s.trimmed,
                    child: IconBtn(
                      Icons.restart_alt_rounded,
                      label: 'Bez przycięcia',
                      size: 20,
                      color: C.muted,
                      onTap: () => _put(s.copyWith(trimStart: 0, trimEnd: () => null)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Section(
            icon: Icons.volume_up_rounded,
            label: 'Głośność',
            value: '${(s.volume * 100).round()}%',
            child: Column(
              children: [
                SliderRow(
                  value: s.volume,
                  min: .05,
                  max: 1,
                  onChanged: (v) => _put(s.copyWith(volume: v)),
                ),
                if (_alarmVol != null)
                  Press(
                    onTap: () async {
                      await Native.showAlarmVolume();
                      Future.delayed(const Duration(seconds: 3), _readVolume);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            _alarmVol == 0 ? Icons.volume_off_rounded : Icons.phone_android_rounded,
                            size: 18,
                            color: _alarmVol == 0 ? C.warning : C.muted,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('Głośność budzika w telefonie', style: T.small)),
                          Text(
                            '${(_alarmVol! * 100 / math.max(1, _alarmMax!)).round()}%',
                            style: TextStyle(
                              color: _alarmVol == 0 ? C.warning : C.text,
                              fontSize: 14,
                              fontFeatures: tabular,
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18, color: C.muted),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Section(
            icon: Icons.graphic_eq_rounded,
            label: 'Fala',
            value: waveName[s.wave],
            child: Column(
              children: [
                Row(
                  children: [
                    for (final w in Wave.values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Press(
                            glowing: s.wave == w,
                            onTap: w == Wave.sample && s.sample == null ? _import : () => _put(s.copyWith(wave: w)),
                            child: AnimatedContainer(
                              duration: kBase,
                              height: 56,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: s.wave == w ? C.raised : C.bg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: s.wave == w ? C.primary.withValues(alpha: .5) : C.border),
                              ),
                              child: w != Wave.sample
                                  ? WaveGlyph(w, width: 40, color: s.wave == w ? C.primary : C.muted)
                                  : AnimatedSwitcher(
                                      duration: kFast,
                                      child: _importing
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: C.primary),
                                            )
                                          : s.sample == null
                                          ? const Icon(Icons.audio_file_outlined, color: C.muted, size: 22)
                                          : SoundGlyph(
                                              s.copyWith(wave: Wave.sample),
                                              width: 40,
                                              height: 24,
                                              color: s.wave == w ? C.primary : C.muted,
                                            ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Reveal(
                  s.wave == Wave.sample || _importError != null,
                  child: Press(
                    onTap: _import,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 0, 0),
                      child: Row(
                        children: [
                          Icon(
                            _importError == null ? Icons.folder_open_rounded : Icons.error_outline_rounded,
                            size: 18,
                            color: _importError == null ? C.muted : C.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _importError ?? 'Inny plik dźwiękowy',
                              style: _importError == null ? T.small : T.small.copyWith(color: C.warning),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18, color: C.muted),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Reveal(
            s.wave != Wave.sample,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Section(
                  icon: Icons.music_note_rounded,
                  label: 'Wysokość',
                  value: '${s.freq.round()} Hz · ${_note(s.freq)}',
                  // logarithmic: equal slider steps are equal musical steps
                  child: SliderRow(
                    value: math.log(s.freq / 110) / math.ln2,
                    min: 0,
                    max: 3,
                    divisions: 36,
                    onChanged: (v) => _put(s.copyWith(freq: 110 * math.pow(2, v).toDouble())),
                  ),
                ),
                Section(
                  icon: Icons.timelapse_rounded,
                  label: 'Długość sygnału',
                  value: '${fmt(s.length)} s',
                  child: SliderRow(
                    value: s.length,
                    min: 2,
                    max: 12,
                    divisions: 20,
                    onChanged: (v) => _put(s.copyWith(length: v)),
                  ),
                ),
                Section(
                  icon: Icons.trending_up_rounded,
                  label: 'Narastanie',
                  value: '${(s.swell * 100).round()}%',
                  child: SliderRow(
                    value: s.swell,
                    min: .1,
                    max: .9,
                    onChanged: (v) => _put(s.copyWith(swell: v)),
                  ),
                ),
              ],
            ),
          ),
          Section(
            icon: Icons.blur_on_rounded,
            label: 'Reverb',
            value: s.reverbOn ? '${(s.reverbMix * 100).round()}%' : null,
            trailing: GlowSwitch(
              on: s.reverbOn,
              onChanged: (v) => _put(s.copyWith(reverbOn: v)),
            ),
            child: Reveal(
              s.reverbOn,
              child: Column(
                children: [
                  SliderRow(
                    label: 'Ilość',
                    value: s.reverbMix,
                    min: 0,
                    max: 1,
                    onChanged: (v) => _put(s.copyWith(reverbMix: v)),
                  ),
                  SliderRow(
                    label: 'Przestrzeń',
                    value: s.reverbSize,
                    min: 0,
                    max: 1,
                    onChanged: (v) => _put(s.copyWith(reverbSize: v)),
                  ),
                ],
              ),
            ),
          ),
          Section(
            icon: Icons.repeat_rounded,
            label: 'Delay',
            value: s.delayOn
                ? '${(s.delayMix * 100).round()}% · ${fmt(double.parse(s.delayTime.toStringAsFixed(2)))} s'
                : null,
            trailing: GlowSwitch(
              on: s.delayOn,
              onChanged: (v) => _put(s.copyWith(delayOn: v)),
            ),
            child: Reveal(
              s.delayOn,
              child: Column(
                children: [
                  SliderRow(
                    label: 'Ilość',
                    value: s.delayMix,
                    min: 0,
                    max: 1,
                    onChanged: (v) => _put(s.copyWith(delayMix: v)),
                  ),
                  SliderRow(
                    label: 'Czas',
                    value: s.delayTime,
                    min: .05,
                    max: 1,
                    onChanged: (v) => _put(s.copyWith(delayTime: v)),
                  ),
                  SliderRow(
                    label: 'Powtórzenia',
                    value: s.delayFeedback,
                    min: 0,
                    max: .8,
                    onChanged: (v) => _put(s.copyWith(delayFeedback: v)),
                  ),
                ],
              ),
            ),
          ),
          Section(
            icon: Icons.equalizer_rounded,
            label: 'Korektor',
            value: s.eqOn ? plural(s.eq.length, 'pasmo', 'pasma', 'pasm') : null,
            // switched on for the first time: one neutral band, and the big editor opens
            trailing: GlowSwitch(
              on: s.eqOn,
              onChanged: (v) {
                final first = v && s.eq.isEmpty;
                _put(s.copyWith(eqOn: v, eq: first ? const [Band(1000, 0)] : null));
                if (first) _openEq();
              },
            ),
            child: Reveal(
              s.eqOn,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Press(
                  onTap: _openEq,
                  child: Stack(
                    children: [
                      EqChart(bands: s.eq, samples: render?.samples, position: position, height: 96),
                      const Positioned(
                        right: 0,
                        top: 0,
                        child: Icon(Icons.open_in_full_rounded, size: 18, color: C.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  static const _names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'H'];
  static String _note(double f) {
    final n = (12 * math.log(f / 440) / math.ln2).round() + 57; // 57 = A4 counted from C0
    return '${_names[n % 12]}${n ~/ 12}';
  }
}

// ======================================================================== rhythm editor

class PatternEditor extends StatefulWidget {
  const PatternEditor({super.key, required this.store, required this.id});
  final Store store;
  final String id;
  @override
  State<PatternEditor> createState() => _PatternEditorState();
}

class _PatternEditorState extends State<PatternEditor> with SingleTickerProviderStateMixin, _Live {
  late String _soundId = store.sounds.first.id; // what the rhythm is heard with

  @override
  Store get store => widget.store;
  Pattern get p => store.pattern(widget.id);
  @override
  Sound get liveSound => store.sound(_soundId);
  @override
  Pattern? get livePattern => p;

  @override
  void initState() {
    super.initState();
    startLive();
  }

  @override
  void dispose() {
    stopLive();
    super.dispose();
  }

  void _put(Pattern n) {
    store.putPattern(n);
    changed();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final p = this.p, s = liveSound;
      final total = p.gains.length * s.length + (p.gains.length - 1) * p.gap;
      return _editorScaffold(
        head: _Head(
          name: p.name,
          onName: (n) => store.putPattern(p.copyWith(name: n)),
          onDelete: store.patterns.length > 1
              ? () {
                  store.removePattern(p.id);
                  Navigator.of(context).pop();
                }
              : null,
        ),
        play: playButton(),
        body: [
          Scope(samples: render?.samples, position: position),
          Section(
            icon: Icons.bar_chart_rounded,
            label: 'Sygnały',
            value: '${fmt(double.parse(total.toStringAsFixed(1)))} s',
            child: Column(
              children: [
                const SizedBox(height: 8),
                PatternChart(
                  gains: p.gains,
                  gap: p.gap,
                  length: s.length,
                  swell: s.swell,
                  volume: s.volume,
                  peaks: render?.peaks,
                  tail: render == null ? 0 : math.max(0, render!.seconds - total),
                  position: position,
                  onChanged: (g) => _put(p.copyWith(gains: g)),
                ),
                CountStepper(
                  text: plural(p.gains.length, 'sygnał', 'sygnały', 'sygnałów'),
                  onMinus: p.gains.length > 1
                      ? () => _put(p.copyWith(gains: p.gains.sublist(0, p.gains.length - 1)))
                      : null,
                  onPlus: p.gains.length < Pattern.maxSignals
                      ? () => _put(p.copyWith(gains: [...p.gains, p.gains.last]))
                      : null,
                ),
              ],
            ),
          ),
          Section(
            icon: Icons.space_bar_rounded,
            label: 'Odstęp',
            value: '${fmt(p.gap)} s',
            child: SliderRow(
              value: p.gap,
              min: 0,
              max: 20,
              divisions: 40,
              onChanged: (v) => _put(p.copyWith(gap: v)),
            ),
          ),
          Section(
            icon: Icons.replay_rounded,
            label: 'Echo',
            value: p.echoes.isEmpty ? 'brak' : p.echoes.map((e) => '+${e.afterMin}').join(' '),
            child: Column(
              children: [
                const SizedBox(height: 8),
                EchoChart(
                  pattern: p,
                  onChanged: (e) => _put(p.copyWith(echoes: e)),
                ),
                CountStepper(
                  text: p.echoes.isEmpty ? 'bez echa' : plural(p.echoes.length, 'echo', 'echa', 'ech'),
                  onMinus: p.echoes.isNotEmpty
                      ? () => _put(p.copyWith(echoes: p.echoes.sublist(0, p.echoes.length - 1)))
                      : null,
                  onPlus: p.echoes.length < Pattern.maxEchoes
                      ? () {
                          final last = p.echoes.isEmpty ? const Echo(0, 1) : p.echoes.last;
                          _put(
                            p.copyWith(echoes: [...p.echoes, Echo(last.afterMin + 15, (last.gain * .8).clamp(.1, 1))]),
                          );
                        }
                      : null,
                ),
              ],
            ),
          ),
          Section(
            icon: Icons.headphones_rounded,
            label: 'Słuchasz z dźwiękiem',
            child: SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                children: [
                  for (final x in store.sounds)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Press(
                        radius: 24,
                        glowing: x.id == _soundId,
                        onTap: () {
                          setState(() => _soundId = x.id);
                          changed();
                        },
                        child: AnimatedContainer(
                          duration: kBase,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: x.id == _soundId ? C.raised : C.bg,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: x.id == _soundId ? C.primary.withValues(alpha: .5) : C.border),
                          ),
                          child: Row(
                            children: [
                              SoundGlyph(x, width: 32, height: 16, color: x.id == _soundId ? C.primary : C.muted),
                              const SizedBox(width: 8),
                              Text(
                                x.name,
                                style: TextStyle(fontSize: 14, color: x.id == _soundId ? C.primary : C.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

// ======================================================================== the equalizer, full screen

/// The equalizer on the whole screen, drawn on its side (the phone is turned by hand, the app does not rotate):
/// close on top, then play, the touched band in words, delete it, add one; the chart fills the rest.
class EqScreen extends StatefulWidget {
  const EqScreen({
    super.key,
    required this.store,
    required this.id,
    required this.render,
    required this.position,
    required this.onPut,
  });
  final Store store;
  final String id;
  final ValueListenable<synth.Render?> render;
  final ValueListenable<double?> position;
  final ValueChanged<Sound> onPut;
  @override
  State<EqScreen> createState() => _EqScreenState();
}

class _EqScreenState extends State<EqScreen> {
  final _selected = ValueNotifier<int?>(null);
  double? _q; // the width while its slider is held: the curve follows, the sound is rendered on release

  Sound get s => widget.store.sound(widget.id);

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _selected.dispose();
    super.dispose();
  }

  void _add() {
    final s = this.s;
    if (s.eq.length >= Sound.maxBands) return;
    // the next band lands in the widest free stretch of the range
    final logs = [
      math.log(Band.minFreq),
      ...s.eq.map((b) => math.log(b.freq)).toList()..sort(),
      math.log(Band.maxFreq),
    ];
    var at = 0;
    for (var i = 1; i < logs.length - 1; i++) {
      if (logs[i + 1] - logs[i] > logs[at + 1] - logs[at]) at = i;
    }
    final f = math.exp((logs[at] + logs[at + 1]) / 2).roundToDouble();
    widget.onPut(s.copyWith(eq: [...s.eq, Band(f, 0)]));
    _selected.value = s.eq.length;
  }

  void _remove() {
    final s = this.s, i = _selected.value;
    if (i == null || i >= s.eq.length) return;
    widget.onPut(s.copyWith(eq: [...s.eq]..removeAt(i)));
    _selected.value = null;
  }

  @override
  Widget build(BuildContext context) => Material(
    color: C.bg,
    child: RotatedBox(
      quarterTurns: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 12, 28, 12),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.store, widget.render, _selected]),
          builder: (context, _) {
            final s = this.s, sel = _selected.value;
            final eq = [...s.eq];
            if (sel != null && sel < eq.length && _q != null) eq[sel] = eq[sel].copyWith(q: _q);
            final b = sel != null && sel < eq.length ? eq[sel] : null;
            return Column(
              children: [
                Row(
                  children: [
                    IconBtn(Icons.close_rounded, label: 'Zamknij', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 4),
                    const Text('Korektor', style: T.title),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 220,
                      child: Fade(
                        b == null
                            ? ''
                            : '${sel! + 1}.  ${hz(b.freq)} · ${gainWords(b.gain)} (${b.gain > 0 ? '+' : ''}${fmt1(b.gain)} dB)',
                        style: const TextStyle(color: C.text, fontSize: 15, fontFeatures: tabular),
                      ),
                    ),
                    // the touched band's width, log scale: wide on the left, narrow on the right
                    Expanded(
                      child: AnimatedOpacity(
                        opacity: b == null ? 0 : 1,
                        duration: kFast,
                        child: IgnorePointer(
                          ignoring: b == null,
                          child: Row(
                            children: [
                              const Text('Szerokość', style: T.small),
                              Expanded(
                                child: Slider(
                                  value: math.log((b?.q ?? 1) / Band.minQ) / math.log(Band.maxQ / Band.minQ),
                                  onChanged: (v) => setState(
                                    () => _q = (Band.minQ * math.pow(Band.maxQ / Band.minQ, v) * 10).round() / 10,
                                  ),
                                  onChangeEnd: (_) {
                                    final q = _q;
                                    _q = null;
                                    if (q != null && sel != null && sel < s.eq.length) {
                                      widget.onPut(s.copyWith(eq: [...s.eq]..[sel] = s.eq[sel].copyWith(q: q)));
                                    }
                                  },
                                ),
                              ),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  'Q ${fmt1(b?.q ?? 1)}',
                                  style: const TextStyle(color: C.text, fontSize: 13, fontFeatures: tabular),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconBtn(
                      Icons.delete_outline_rounded,
                      label: 'Usuń pasmo',
                      color: C.muted,
                      onTap: b == null ? null : _remove,
                    ),
                    IconBtn(Icons.add_rounded, label: 'Dodaj pasmo', onTap: s.eq.length < Sound.maxBands ? _add : null),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: EqChart(
                    bands: eq,
                    samples: widget.render.value?.samples,
                    position: widget.position,
                    selected: _selected,
                    onChanged: (e) => widget.onPut(s.copyWith(eq: e)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
