import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/model.dart';
import '../core/store.dart';
import '../ui/parts.dart';
import '../ui/theme.dart';

/// "Losowe sygnały · 4 dziennie · 10–22", or "wyłączone".
String randomWords(RandomSignals r) =>
    r.on ? 'Losowe sygnały · ${r.count} dziennie · ${r.from}–${r.to}' : 'Losowe sygnały · wyłączone';

/// Random signals by day: how many a day and the hours they may fall in.
class RandomSheet extends StatelessWidget {
  const RandomSheet({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final r = store.randoms;
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Losowe sygnały', style: T.title),
            const SizedBox(height: 4),
            const Text('W ciągu dnia, o losowych porach, żeby wejść w nawyk sprawdzania snu.', style: T.small),
            Section(
              icon: Icons.notifications_none_rounded,
              label: 'Ile dziennie',
              child: Center(
                child: CountStepper(
                  text: r.on ? '${r.count}' : 'wyłączone',
                  onMinus: r.on ? () => store.setRandoms(r.copyWith(count: r.count - 1)) : null,
                  onPlus: r.count < 10 ? () => store.setRandoms(r.copyWith(count: r.count + 1)) : null,
                ),
              ),
            ),
            Reveal(
              r.on,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Section(
                    icon: Icons.schedule_rounded,
                    label: 'Od godziny',
                    value: '${two(r.from)}:00',
                    child: SliderRow(
                      value: r.from.toDouble(),
                      min: 0,
                      max: 23,
                      divisions: 23,
                      onChanged: (v) => store.setRandoms(r.copyWith(from: v.round(), to: r.to <= v.round() ? v.round() + 1 : r.to)),
                    ),
                  ),
                  Section(
                    icon: Icons.schedule_rounded,
                    label: 'Do godziny',
                    value: '${two(r.to)}:00',
                    child: SliderRow(
                      value: r.to.toDouble(),
                      min: 1,
                      max: 24,
                      divisions: 23,
                      onChanged: (v) => store.setRandoms(r.copyWith(to: v.round(), from: r.from >= v.round() ? v.round() - 1 : r.from)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
