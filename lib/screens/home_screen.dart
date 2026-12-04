import 'dart:async';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/model.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../ui/charts.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';
import 'alarm_sheet.dart';
import 'sound_lab.dart';

/// The one main screen: the next ring as a countdown ring, the list of alarms, one action to add.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store});
  final Store store;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _now = ValueNotifier(DateTime.now());
  Timer? _tick;
  ({int volume, int max, bool exact, bool playing})? _health;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTick();
    _checkHealth();
  }

  /// The countdown changes once a minute; tick on the minute boundary, not every frame.
  void _startTick() {
    _tick?.cancel();
    final now = DateTime.now();
    _now.value = now;
    _tick = Timer(Duration(seconds: 60 - now.second, milliseconds: -now.millisecond + 20), () {
      _now.value = DateTime.now();
      _tick = Timer.periodic(const Duration(minutes: 1), (_) => _now.value = DateTime.now());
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
    super.dispose();
  }

  Future<void> _edit([Alarm? a]) async {
    await showSheet<void>(context, (_) => AlarmSheet(store: store, alarm: a));
    _now.value = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => Column(
            children: [
              _topBar(),
              Expanded(flex: 5, child: _hero()),
              _warnings(),
              Expanded(flex: 4, child: _list()),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: PillButton(label: 'Nowy budzik', icon: Icons.add_rounded, onTap: () => _edit()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
    child: Row(
      children: [
        const SizedBox(width: 8),
        const Text('WakeUp', style: TextStyle(color: C.muted, fontSize: 15, letterSpacing: .5)),
        const Spacer(),
        IconBtn(
          Icons.graphic_eq_rounded,
          label: 'Dźwięki',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SoundLab(store: store))),
        ),
      ],
    ),
  );

  Widget _hero() => ValueListenableBuilder<DateTime>(
    valueListenable: _now,
    builder: (context, now, _) {
      final next = store.next(now);
      final left = next?.$2.difference(now);
      return ValueListenableBuilder<bool>(
        valueListenable: Native.playing,
        builder: (context, playing, _) => Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: DayDial(
                now: now,
                next: next?.$2,
                marks: _marks(now),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: kSlow,
                    switchInCurve: kIn,
                    switchOutCurve: kOut,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: c),
                    ),
                    child: playing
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

  /// Every alarm on the dial: where it rings next when on, at its clock time when off.
  List<DialMark> _marks(DateTime now) => [
    for (final a in store.alarms)
      if (a.nextRing(now) case final t?)
        (at: t, on: true)
      else if (!a.isDelay)
        (at: DateTime(now.year, now.month, now.day, a.hour, a.minute), on: false)
      else if (a.fireAt != null)
        (at: DateTime.fromMillisecondsSinceEpoch(a.fireAt!), on: false),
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

  Widget _empty(DateTime now) => Column(
    key: const ValueKey('empty'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(clock(now), style: T.huge.copyWith(color: C.faint)),
      const SizedBox(height: 12),
      const Text('Brak budzika', style: TextStyle(color: C.muted, fontSize: 16)),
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
        _Warning(icon: Icons.alarm_off_rounded, text: 'Zezwól na dokładne budziki', onTap: Native.openExactAlarmSettings),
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

  Widget _list() {
    final alarms = [...store.alarms]..sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    if (alarms.isEmpty) {
      return const Center(child: Icon(Icons.nights_stay_outlined, color: C.faint, size: 32));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: alarms.length,
      itemBuilder: (context, i) =>
          _AlarmRow(key: ValueKey(alarms[i].id), alarm: alarms[i], store: store, now: _now, onTap: () => _edit(alarms[i])),
    );
  }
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
  const _AlarmRow({super.key, required this.alarm, required this.store, required this.now, required this.onTap});
  final Alarm alarm;
  final Store store;
  final ValueNotifier<DateTime> now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    final big = a.isDelay
        ? (a.enabled && a.fireAt != null ? clock(DateTime.fromMillisecondsSinceEpoch(a.fireAt!)) : '+${span(a.afterMinutes!)}')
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
        scale: .98,
        child: AnimatedOpacity(
          duration: kBase,
          opacity: a.enabled ? 1 : .45,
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
                          final when = a.isDelay ? 'minutnik ${span(a.afterMinutes!)}' : daysWords(a.days);
                          return Text(at == null ? when : '$when · ${inWords(at.difference(t))}', style: T.small);
                        },
                      ),
                    ],
                  ),
                ),
                PatternGlyph(store.patternOf(a), color: a.enabled ? C.text : C.muted, width: 48, height: 18),
                const SizedBox(width: 8),
                GlowSwitch(on: a.enabled, onChanged: (_) => store.toggle(a)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
