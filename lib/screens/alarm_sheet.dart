import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/model.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../ui/charts.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';

/// New or edited alarm: at a clock time (once or on chosen days) or after a delay; one of the saved sounds and
/// one of the saved rhythms (a tap plays them).
class AlarmSheet extends StatefulWidget {
  const AlarmSheet({super.key, required this.store, this.alarm});
  final Store store;
  final Alarm? alarm;
  @override
  State<AlarmSheet> createState() => _AlarmSheetState();
}

class _AlarmSheetState extends State<AlarmSheet> {
  static int _lastMode = 0; // the sheet opens in the mode used last time

  late int mode = widget.alarm == null ? _lastMode : (widget.alarm!.isDelay ? 1 : 0);

  /// A running delay alarm opens on its real ring time: the wheels show what is left, the clock wheels its hour.
  late final DateTime? _running = () {
    final a = widget.alarm;
    final t = a == null || !a.isDelay ? null : a.nextRing(DateTime.now());
    return t;
  }();
  late int hour = _running?.hour ?? widget.alarm?.hour ?? 6, minute = _running?.minute ?? widget.alarm?.minute ?? 0;
  late final int _delay = _running == null
      ? widget.alarm?.afterMinutes ?? 240
      : (_running.difference(DateTime.now()).inSeconds / 60).ceil().clamp(1, 24 * 60 - 1);
  late int delayH = _delay ~/ 60, delayM = _delay % 60;

  /// Untouched, a running delay alarm keeps its exact moment (the wheels round it to minutes).
  bool _moved = false;
  bool get _keep => _running != null && mode == 1 && !_moved;
  late Set<int> days = {...?widget.alarm?.days};
  late String soundId = store.sound(widget.alarm?.soundId ?? '').id;
  late String patternId = store.pattern(widget.alarm?.patternId ?? '').id;

  Store get store => widget.store;

  Alarm _draft() => Alarm(
    id: widget.alarm?.id ?? Store.newId(),
    hour: hour,
    minute: minute,
    days: mode == 0 ? days : const {},
    afterMinutes: mode == 1 ? delayH * 60 + delayM : null,
    soundId: soundId,
    patternId: patternId,
  );

  Alarm _armed(DateTime now) {
    final a = _draft();
    return _keep
        ? a.copyWith(enabled: true, afterMinutes: () => widget.alarm!.afterMinutes, fireAt: () => widget.alarm!.fireAt)
        : a.armed(now);
  }

  void _save() {
    _lastMode = mode;
    store.putAlarm(_armed(DateTime.now()));
    Navigator.of(context).pop();
  }

  void _listen() {
    if (store.native) store.preview(store.sound(soundId), store.pattern(patternId));
  }

  @override
  void dispose() {
    if (Native.playing.value && store.native) Native.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final at = _armed(now).nextRing(now);
    final valid = mode == 0 || delayH * 60 + delayM > 0;
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented(
            options: const [(Icons.schedule_rounded, 'O godzinie'), (Icons.hourglass_bottom_rounded, 'Za')],
            position: mode.toDouble(),
            onPick: (i) => setState(() => mode = i),
          ),
          const SizedBox(height: 16),
          Fade(
            !valid || at == null
                ? 'Ustaw czas'
                : 'Włączy się ${mode == 0 ? '' : 'o ${clock(at)}, '}${inWords(at.difference(now))}',
            style: const TextStyle(color: C.muted, fontSize: 15, fontFeatures: tabular),
            align: TextAlign.center,
          ),
          SizedBox(
            height: _Wheels.height,
            child: AnimatedSwitcher(
              duration: kBase,
              switchInCurve: kIn,
              switchOutCurve: kOut,
              child: mode == 0
                  ? _Wheels(
                      key: const ValueKey('at'),
                      h: hour,
                      m: minute,
                      onH: (v) => setState(() => hour = v),
                      onM: (v) => setState(() => minute = v),
                    )
                  : _Wheels(
                      key: const ValueKey('in'),
                      h: delayH,
                      m: delayM,
                      hLabel: 'godz.',
                      mLabel: 'min',
                      onH: (v) => setState(() {
                        delayH = v;
                        _moved = true;
                      }),
                      onM: (v) => setState(() {
                        delayM = v;
                        _moved = true;
                      }),
                    ),
            ),
          ),
          // the same height in both modes, so the sheet never jumps under the finger
          AnimatedSwitcher(
            duration: kBase,
            switchInCurve: kIn,
            switchOutCurve: kOut,
            child: mode == 0 ? _days() : _quick(),
          ),
          Section(
            icon: Icons.graphic_eq_rounded,
            label: 'Dźwięk',
            child: _chips(
              [
                for (final s in store.sounds)
                  (s.id, s.name, SoundGlyph(s, width: 32, height: 16, color: s.id == soundId ? C.primary : C.muted)),
              ],
              soundId,
              (id) {
                setState(() => soundId = id);
                _listen();
              },
            ),
          ),
          Section(
            icon: Icons.bar_chart_rounded,
            label: 'Rytm',
            child: _chips(
              [
                for (final p in store.patterns)
                  (
                    p.id,
                    p.name,
                    PatternGlyph(p, width: 36, height: 16, color: p.id == patternId ? C.primary : C.muted),
                  ),
              ],
              patternId,
              (id) {
                setState(() => patternId = id);
                _listen();
              },
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              if (widget.alarm != null)
                IconBtn(
                  Icons.delete_outline_rounded,
                  label: 'Usuń budzik',
                  color: C.danger,
                  onTap: () {
                    store.removeAlarm(widget.alarm!.id);
                    Navigator.of(context).pop();
                  },
                ),
              const Spacer(),
              PillButton(
                label: widget.alarm?.enabled == true ? 'Zapisz' : 'Włącz',
                icon: Icons.alarm_on_rounded,
                onTap: valid ? _save : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  static const _quickMinutes = [20, 60, 240, 360, 480];

  /// One tap for the usual delays; the wheels glide to it.
  Widget _quick() => Padding(
    key: const ValueKey('quick'),
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        for (final m in _quickMinutes)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Press(
                radius: 21,
                glowing: delayH * 60 + delayM == m,
                onTap: () => setState(() {
                  delayH = m ~/ 60;
                  delayM = m % 60;
                  _moved = true;
                }),
                child: AnimatedContainer(
                  duration: kBase,
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: delayH * 60 + delayM == m ? C.raised : Colors.transparent,
                    borderRadius: BorderRadius.circular(21),
                    border: Border.all(color: delayH * 60 + delayM == m ? C.primary.withValues(alpha: .6) : C.border),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      m < 60 ? '$m min' : '${m ~/ 60} h',
                      style: TextStyle(color: delayH * 60 + delayM == m ? C.primary : C.muted, fontSize: 14),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _days() => Padding(
    key: const ValueKey('days'),
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var d = 1; d <= 7; d++)
          Press(
            radius: 21,
            glowing: days.contains(d),
            onTap: () => setState(() => days.contains(d) ? days.remove(d) : days.add(d)),
            child: AnimatedContainer(
              duration: kBase,
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: days.contains(d) ? C.raised : Colors.transparent,
                border: Border.all(color: days.contains(d) ? C.primary.withValues(alpha: .6) : C.border),
              ),
              child: Text(
                dayLetter[d - 1],
                style: TextStyle(color: days.contains(d) ? C.primary : C.muted, fontSize: 14),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _chips(List<(String, String, Widget)> items, String chosen, ValueChanged<String> pick) => SizedBox(
    height: 48,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, i) {
        final (id, name, glyph) = items[i];
        final on = id == chosen;
        return Press(
          radius: 24,
          glowing: on,
          onTap: () => pick(id),
          child: AnimatedContainer(
            duration: kBase,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: on ? C.raised : C.bg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: on ? C.primary.withValues(alpha: .5) : C.border),
            ),
            child: Row(
              children: [
                glyph,
                const SizedBox(width: 8),
                Text(name, style: TextStyle(fontSize: 14, color: on ? C.primary : C.muted)),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Hours and minutes like the system clock: a flat column of five numbers, the middle one white, the others
/// greying with distance; a soft tick on every step.
class _Wheels extends StatefulWidget {
  const _Wheels({
    super.key,
    required this.h,
    required this.m,
    required this.onH,
    required this.onM,
    this.hLabel,
    this.mLabel,
  });
  final int h, m;
  final ValueChanged<int> onH, onM;
  final String? hLabel, mLabel;

  static const extent = 52.0, height = extent * 5;

  @override
  State<_Wheels> createState() => _WheelsState();
}

class _WheelsState extends State<_Wheels> {
  // start deep inside a long list so it scrolls "forever" both ways
  late final _hc = FixedExtentScrollController(initialItem: 24 * 500 + widget.h);
  late final _mc = FixedExtentScrollController(initialItem: 60 * 500 + widget.m);

  @override
  void didUpdateWidget(_Wheels old) {
    super.didUpdateWidget(old);
    _glide(_hc, widget.h, 24);
    _glide(_mc, widget.m, 60);
  }

  /// A value set from outside (a quick chip): the wheel takes the shortest way to it.
  void _glide(FixedExtentScrollController c, int to, int count) {
    if (!c.hasClients) return;
    final cur = c.selectedItem;
    if (cur % count == to) return;
    var d = (to - cur % count) % count;
    if (d > count / 2) d -= count;
    c.animateToItem(cur + d, duration: kSlow, curve: kIn);
  }

  @override
  void dispose() {
    _hc.dispose();
    _mc.dispose();
    super.dispose();
  }

  Widget _wheel(FixedExtentScrollController c, int count, ValueChanged<int> on) => SizedBox(
    width: 88,
    child: ListWheelScrollView.useDelegate(
      controller: c,
      itemExtent: _Wheels.extent,
      diameterRatio: 1000, // flat, like the system clock
      perspective: .0001,
      physics: const FixedExtentScrollPhysics(),
      onSelectedItemChanged: (i) {
        HapticFeedback.selectionClick();
        on(i % count);
      },
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: count * 1000,
        builder: (context, i) => AnimatedBuilder(
          animation: c,
          builder: (context, _) {
            final at = c.hasClients ? c.offset / _Wheels.extent : c.initialItem.toDouble();
            final d = (i - at).abs().clamp(0.0, 2.5);
            final color = Color.lerp(C.primary, C.faint, (d / 2).clamp(0.0, 1.0))!;
            return Center(
              child: Text(
                two(i % count),
                style: TextStyle(
                  fontSize: 40 - 4 * d.clamp(0.0, 1.0),
                  fontWeight: FontWeight.w300,
                  color: color,
                  fontFeatures: tabular,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _label(String t) => SizedBox(
    width: 44,
    child: Padding(
      padding: const EdgeInsets.only(top: 10, left: 2),
      child: Text(t, style: T.label),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (widget.hLabel != null) const SizedBox(width: 44),
      _wheel(_hc, 24, widget.onH),
      if (widget.hLabel != null)
        _label(widget.hLabel!)
      else
        const SizedBox(
          width: 40,
          child: Center(
            child: Text(
              ':',
              style: TextStyle(fontSize: 36, fontWeight: FontWeight.w300, color: C.muted),
            ),
          ),
        ),
      _wheel(_mc, 60, widget.onM),
      if (widget.mLabel != null) _label(widget.mLabel!),
    ],
  );
}
