import 'package:flutter/material.dart';

import '../ui/logo.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';

const _steps = <(IconData, String, String)>[
  (
    Icons.nights_stay_outlined,
    'Sygnał ze snu',
    'Pamiętasz muzykę z Incepcji, która mówiła: to sen? Tu jest naprawdę: cichy sygnał, który zna twój sen.',
  ),
  (
    Icons.bedtime_outlined,
    'W nocy',
    'Ustaw budzik na noc. Sygnał dotrze do ciebie we śnie i przypomni, że śnisz.',
  ),
  (
    Icons.wb_sunny_outlined,
    'W dzień',
    'Losowe sygnały przez cały dzień budują nawyk. Z czasem ten sam odruch pojawi się też we śnie.',
  ),
  (
    Icons.help_outline_rounded,
    'Gdy go usłyszysz',
    'Sprawdź, czy śnisz: podskocz i zobacz, czy unosisz się w powietrzu. Zatkaj nos i spróbuj oddychać.',
  ),
  (
    Icons.auto_awesome_outlined,
    'Jeśli się uda',
    'Oddychasz przez zatkany nos albo lecisz? Śnisz. Zostań w tym śnie.',
  ),
];

/// A one-page manual: what the signal is for and the reality check to do when it rings.
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                const SizedBox(width: 8),
                const Logo(),
                const Spacer(),
                IconBtn(Icons.close_rounded, label: 'Zamknij', onTap: () => Navigator.of(context).maybePop()),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
              children: [
                for (var i = 0; i < _steps.length; i++) _Step(_steps[i], i),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: PillButton(label: 'Rozumiem', icon: Icons.check_rounded, onTap: () => Navigator.of(context).maybePop()),
          ),
        ],
      ),
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step(this.step, this.index);
  final (IconData, String, String) step;
  final int index;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: 500 + index * 140),
    curve: kIn,
    builder: (context, t, child) =>
        Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 14), child: child)),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: C.border),
              boxShadow: glow(C.primary, .5),
            ),
            child: Icon(step.$1, size: 22, color: C.primary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(step.$2, style: T.title),
                const SizedBox(height: 4),
                Text(step.$3, style: const TextStyle(color: C.muted, fontSize: 14, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
