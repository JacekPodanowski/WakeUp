import 'dart:async';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/model.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../ui/charts.dart';
import '../ui/logo.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';
import 'alarm_sheet.dart';
import 'guide_screen.dart';
import 'random_sheet.dart';
import 'sound_lab.dart';

/// The one main screen: the day dial (turn it to set a timer), the list of alarms, one action to add.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store});
  final Store store;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _now = ValueNotifier(DateTime.now());
  final _turn = ValueNotifier<Duration?>(null); // the timer a finger is setting on the dial
  final _focus = ValueNotifier<({DateTime at, Alarm? alarm})?>(null); // a tapped spot on the dial, shown in its middle
  Timer? _focusEnd;
  final _picked = <String>{}; // alarms held in the list, ready to delete
  Timer? _tick;
  ({int volume, int max, bool exact, bool lockScreen, bool playing})? _health;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTick();
    _checkHealth();
    if (store.native && !store.guideSeen) {
      // the first launch opens the guide once
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openGuide();
      });
    }
  }

  void _openGuide() {
    store.markGuideSeen();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GuideScreen()));
  }

  /// The countdown changes once a minute; tick on the minute boundary, not every frame.
  void _startTick() {
    _tick?.cancel();
    final now = DateTime.now();
    _now.value = now;
    store.tidy();
    _tick = Timer(Duration(seconds: 60 - now.second, milliseconds: -now.millisecond + 20), () {
      _now.value = DateTime.now();
      store.tidy();
      _tick = Timer.periodic(const Duration(minutes: 1), (_) {
        _now.value = DateTime.now();
        store.tidy();
      });
    });
  }

  Future<void> _checkHealth() async {
    if (!store.native) return;
    try {
      final h = await Native.status();
      if (mounted) setState(() => _health = h);
    } catch (e) {
      debugPrint('[home] status failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _startTick();
      _checkHealth();
    } else if (s == AppLifecycleState.paused) {
      store.flush();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _focusEnd?.cancel();
    super.dispose();
  }

  /// Turning the dial adds a one-time timer with the default sound and rhythm; tap it in the list to change it.
  void _setTimer(Duration d) {
    final now = DateTime.now();
    store.putAlarm(
      Alarm(
        id: Store.newId(),
        afterMinutes: d.inMinutes,
        soundId: store.sounds.first.id,
        patternId: store.patterns.first.id,
      ).armed(now),
    );
    _now.value = now;
  }

  /// A tap on the dial: the alarm nearest the spot (within 20 minutes) or just the moment, for a few seconds.
  void _tapAt(DateTime t) {
    final now = _now.value;
    ({DateTime at, Alarm? alarm})? best;
    var gap = 20;
    for (final m in _marks(now)) {
      var d = (m.at.difference(t).inMinutes % (24 * 60)).abs();
      d = d > 12 * 60 ? 24 * 60 - d : d;
      if (d <= gap) {
        gap = d;
        best = (at: m.at, alarm: store.alarms.firstWhere((a) => a.id == m.id));
      }
    }
    final at = DateTime(t.year, t.month, t.day, t.hour, (t.minute / 5).round() * 5);
    _focus.value = best ?? (at: at, alarm: null);
    _focusEnd?.cancel();
    _focusEnd = Timer(const Duration(seconds: 5), () => _focus.value = null);
  }

  void _pick(Alarm a) => setState(() => _picked.contains(a.id) ? _picked.remove(a.id) : _picked.add(a.id));

  void _pickWhere(bool Function(Alarm) test) => setState(
    () => _picked.addAll([
      for (final a in store.alarms)
        if (test(a)) a.id,
    ]),
  );

  void _deletePicked() {
    for (final id in _picked) {
      store.removeAlarm(id);
    }
    setState(_picked.clear);
  }

  Future<void> _edit([Alarm? a]) async {
    _focus.value = null;
    await showSheet<void>(context, (_) => AlarmSheet(store: store, alarm: a));
    _now.value = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _picked.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(_picked.clear);
      },
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) => Column(
              children: [
                _topBar(),
                Expanded(flex: 5, child: _hero()),
                _warnings(),
                _randomRow(),
                Expanded(flex: 4, child: _list()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The app's name and the library, or, while alarms are held: how many, and delete.
  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
    child: AnimatedSwitcher(
      duration: kBase,
      switchInCurve: kIn,
      switchOutCurve: kOut,
      child: _picked.isEmpty
          ? Row(
              key: const ValueKey('bar'),
              children: [
                const SizedBox(width: 8),
                const Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Logo()),
                ),
                IconBtn(Icons.help_outline_rounded, label: 'Przewodnik', color: C.muted, size: 22, onTap: _openGuide),
                const Spacer(),
                IconBtn(Icons.add_rounded, label: 'Nowy budzik', onTap: () => _edit()),
                IconBtn(
                  Icons.graphic_eq_rounded,
                  label: 'Dźwięki',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SoundLab(store: store))),
                ),
              ],
            )
          : Row(
              key: const ValueKey('picked'),
              children: [
                IconBtn(Icons.close_rounded, label: 'Anuluj', onTap: () => setState(_picked.clear)),
                const SizedBox(width: 4),
                Text('${_picked.length}', style: T.title.copyWith(fontFeatures: tabular)),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          _PickChip('Wszystkie', () => _pickWhere((a) => true)),
                          const SizedBox(width: 6),
                          _PickChip('Wyłączone', () => _pickWhere((a) => !a.enabled)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconBtn(Icons.delete_outline_rounded, label: 'Usuń zaznaczone', color: C.danger, onTap: _deletePicked),
              ],
            ),
    ),
  );

  Widget _hero() => ValueListenableBuilder<DateTime>(
    valueListenable: _now,
    builder: (context, now, _) {
      final next = store.next(now);
      final left = next?.$2.difference(now);
      return ListenableBuilder(
        listenable: Listenable.merge([Native.ringing, _focus]),
        builder: (context, _) {
          final playing = Native.ringing.value;
          return Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: DayDial(
                  now: now,
                  next: next?.$2,
                  marks: _marks(now),
                  focus: _focus.value?.at,
                  onTapAt: playing ? null : _tapAt,
                  onDrag: (d) {
                    _focus.value = null;
                    _turn.value = d;
                  },
                  onSet: playing ? null : _setTimer,
                  child: Center(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([_turn, _focus]),
                      builder: (context, _) => AnimatedSwitcher(
                        duration: kSlow,
                        switchInCurve: kIn,
                        switchOutCurve: kOut,
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: c),
                        ),
                        child: _turn.value != null
                            ? _turning(now, _turn.value!)
                            : _focus.value != null
                            ? _focused(now, _focus.value!)
                            : playing
                            ? _playing()
                            : next == null
                            ? _empty(now)
                            : _countdown(next.$1, next.$2, left!),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  /// Every alarm on the dial: where it rings next when on, at its clock time when off.
  List<DialMark> _marks(DateTime now) => [
    for (final a in store.alarms)
      if (a.nextRing(now) case final t?)
        (id: a.id, at: t, on: true)
      else if (!a.isDelay)
        (id: a.id, at: DateTime(now.year, now.month, now.day, a.hour, a.minute), on: false)
      else if (a.fireAt != null)
        (id: a.id, at: DateTime.fromMillisecondsSinceEpoch(a.fireAt!), on: false),
  ];

  Widget _countdown(Alarm a, DateTime at, Duration left) => Column(
    key: const ValueKey('countdown'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Fade(clock(at), style: T.huge),
      const SizedBox(height: 12),
      Fade(
        'Włączy się ${inWords(left)}',
        style: const TextStyle(color: C.text, fontSize: 16, fontFeatures: tabular),
      ),
      const SizedBox(height: 16),
      PatternGlyph(store.patternOf(a), color: C.muted, width: 64, height: 20),
    ],
  );

  /// While the dial turns: when it will ring, updated in place on every 5-minute step.
  Widget _turning(DateTime now, Duration d) => Column(
    key: const ValueKey('turning'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(clock(now.add(d)), style: T.huge),
      const SizedBox(height: 12),
      Text(
        d.inMinutes < 5 ? 'Obracaj dalej' : 'Włączy się za ${span(d.inMinutes)}',
        style: const TextStyle(color: C.text, fontSize: 16, fontFeatures: tabular),
      ),
      const SizedBox(height: 16),
      PatternGlyph(store.patterns.first, color: C.muted, width: 64, height: 20),
    ],
  );

  /// A tapped spot: its alarm (tap to change it) or just the moment, and how to set a timer there.
  Widget _focused(DateTime now, ({DateTime at, Alarm? alarm}) f) {
    final a = f.alarm;
    var at = f.at;
    // a tap just behind "now" means now, not tomorrow
    if (!at.isAfter(now)) at = now.difference(at).inMinutes < 15 ? now : at.add(const Duration(days: 1));
    if (a == null) {
      return Column(
        key: ValueKey('spot${f.at}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(clock(at), style: T.huge.copyWith(color: C.muted)),
          const SizedBox(height: 12),
          Text(
            inWords(at.difference(now)),
            style: const TextStyle(color: C.text, fontSize: 16, fontFeatures: tabular),
          ),
          const SizedBox(height: 16),
          const Text('Przytrzymaj i obróć, by ustawić', style: TextStyle(color: C.muted, fontSize: 13)),
        ],
      );
    }
    final ring = a.nextRing(now);
    return Press(
      key: ValueKey('alarm${a.id}'),
      onTap: () => _edit(a),
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(clock(f.at), style: T.huge.copyWith(color: a.enabled ? C.primary : C.muted)),
            const SizedBox(height: 12),
            Text(
              ring == null ? 'wyłączony' : 'Włączy się ${inWords(ring.difference(now))}',
              style: const TextStyle(color: C.text, fontSize: 16, fontFeatures: tabular),
            ),
            const SizedBox(height: 10),
            Text('${store.soundOf(a).name} · ${store.patternOf(a).name}', style: T.small),
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PatternGlyph(store.patternOf(a), color: C.muted, width: 48, height: 18),
                const SizedBox(width: 10),
                const Icon(Icons.edit_outlined, color: C.muted, size: 16),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(DateTime now) => Column(
    key: const ValueKey('empty'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(clock(now), style: T.huge.copyWith(color: C.faint)),
      const SizedBox(height: 12),
      const Text('Przytrzymaj tarczę i obróć: minutnik', style: TextStyle(color: C.muted, fontSize: 14)),
    ],
  );

  Widget _playing() => Column(
    key: const ValueKey('playing'),
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.graphic_eq_rounded, size: 48, color: C.primary),
      const SizedBox(height: 16),
      PillButton(label: 'Zatrzymaj', icon: Icons.stop_rounded, primary: false, onTap: Native.stop),
    ],
  );

  /// Only what will really stop the alarm from being heard, with the fix one tap away.
  Widget _warnings() {
    final h = _health;
    final items = <Widget>[
      if (h != null && h.volume == 0)
        _Warning(
          icon: Icons.volume_off_rounded,
          text: 'Głośność budzika jest wyciszona',
          onTap: () async {
            await Native.showAlarmVolume();
            Future.delayed(const Duration(seconds: 3), _checkHealth);
          },
        ),
      if (h != null && !h.exact)
        _Warning(
          icon: Icons.alarm_off_rounded,
          text: 'Zezwól na dokładne budziki',
          onTap: Native.openExactAlarmSettings,
        ),
      if (h != null && !h.lockScreen)
        _Warning(
          icon: Icons.screen_lock_portrait_rounded,
          text: 'Pokaż budzik na zablokowanym ekranie',
          onTap: Native.openLockScreenSettings,
        ),
    ];
    return ValueListenableBuilder<String?>(
      valueListenable: store.problem,
      builder: (context, problem, _) => AnimatedSize(
        duration: kBase,
        curve: kIn,
        child: Column(
          children: [
            ...items,
            if (problem != null) _Warning(icon: Icons.error_outline_rounded, text: problem, color: C.danger),
          ],
        ),
      ),
    );
  }

  /// One quiet line under the dial: the random signals, tap to set them.
  Widget _randomRow() => Press(
    onTap: () => showSheet<void>(context, (_) => RandomSheet(store: store)),
    radius: 20,
    child: SizedBox(
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.shuffle_rounded, size: 16, color: store.randoms.on ? C.primary : C.muted),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Fade(
                randomWords(store.randoms),
                style: TextStyle(color: store.randoms.on ? C.text : C.muted, fontSize: 13, fontFeatures: tabular),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _list() {
    // what rings first is on top; switched-off ones follow by their clock time
    final now = _now.value;
    int key(Alarm a) => a.nextRing(now)?.millisecondsSinceEpoch ?? (1 << 52) + a.hour * 60 + a.minute;
    final alarms = [...store.alarms]..sort((a, b) => key(a).compareTo(key(b)));
    if (alarms.isEmpty) {
      return const Center(child: Icon(Icons.nights_stay_outlined, color: C.faint, size: 32));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: alarms.length,
      itemBuilder: (context, i) => _AlarmRow(
        key: ValueKey(alarms[i].id),
        alarm: alarms[i],
        store: store,
        now: _now,
        picked: _picked.contains(alarms[i].id),
        picking: _picked.isNotEmpty,
        onTap: () => _picked.isEmpty ? _edit(alarms[i]) : _pick(alarms[i]),
        onLongPress: () => _pick(alarms[i]),
      ),
    );
  }
}

/// A quick pick in the selection bar ("Wszystkie", "Wyłączone").
class _PickChip extends StatelessWidget {
  const _PickChip(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    radius: 18,
    child: Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: C.border),
      ),
      child: Text(label, style: const TextStyle(color: C.text, fontSize: 13)),
    ),
  );
}

class _Warning extends StatelessWidget {
  const _Warning({required this.icon, required this.text, this.onTap, this.color = C.warning});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Press(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: .4)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: TextStyle(color: color, fontSize: 14)),
            ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, color: color, size: 20),
          ],
        ),
      ),
    ),
  );
}

/// One alarm: its time big and thin, when it repeats, its pattern drawn, the switch. Swipe left to delete.
class _AlarmRow extends StatelessWidget {
  const _AlarmRow({
    super.key,
    required this.alarm,
    required this.store,
    required this.now,
    required this.picked,
    required this.picking,
    required this.onTap,
    required this.onLongPress,
  });
  final Alarm alarm;
  final Store store;
  final ValueNotifier<DateTime> now;
  final bool picked, picking; // this row is held; some row is held (taps pick instead of open)
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    final big = a.isDelay
        ? (a.enabled && a.fireAt != null
              ? clock(DateTime.fromMillisecondsSinceEpoch(a.fireAt!))
              : '+${span(a.afterMinutes!)}')
        : '${two(a.hour)}:${two(a.minute)}';
    return Dismissible(
      key: ValueKey('d${a.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => store.removeAlarm(a.id),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline_rounded, color: C.danger),
      ),
      child: Press(
        onTap: onTap,
        onLongPress: onLongPress,
        glowing: picked,
        scale: .98,
        child: AnimatedOpacity(
          duration: kBase,
          opacity: a.enabled || picked ? 1 : .45,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(big, style: T.big),
                      const SizedBox(height: 4),
                      ValueListenableBuilder<DateTime>(
                        valueListenable: now,
                        builder: (context, t, _) {
                          final at = a.nextRing(t);
                          final when = a.isDelay
                              ? (at == null ? 'minutnik ${span(a.afterMinutes!)}' : 'minutnik')
                              : daysWords(a.days);
                          return Text(
                            at == null ? when : '$when · ${inWords(at.difference(t))}',
                            style: T.small,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                PatternGlyph(store.patternOf(a), color: a.enabled ? C.text : C.muted, width: 48, height: 18),
                const SizedBox(width: 8),
                AnimatedSwitcher(
                  duration: kBase,
                  child: picking
                      ? SizedBox(
                          key: const ValueKey('pick'),
                          width: 52,
                          height: 32,
                          child: Icon(
                            picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            color: picked ? C.primary : C.faint,
                          ),
                        )
                      : GlowSwitch(key: const ValueKey('switch'), on: a.enabled, onChanged: (_) => store.toggle(a)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
