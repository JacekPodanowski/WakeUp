import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Every tappable thing: shrinks a little and glows while pressed, eased both ways. No ripples.
class Press extends StatefulWidget {
  const Press({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 16,
    this.glowing = false,
    this.scale = .96,
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double radius, scale;
  final bool glowing; // a chosen item keeps its glow
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              _set(false);
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: kFast,
        curve: kIn,
        child: AnimatedContainer(
          duration: kBase,
          curve: kIn,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: (_down || widget.glowing) ? glow() : noGlow(),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A bare icon in a 48 dp target; label = tooltip + semantics.
class IconBtn extends StatelessWidget {
  const IconBtn(this.icon, {super.key, required this.label, required this.onTap, this.color = C.text, this.size = 24});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      label: label,
      child: Press(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, size: size, color: onTap == null ? C.faint : color),
        ),
      ),
    ),
  );
}

/// The one primary action: a white pill with black text and its icon.
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.icon, required this.onTap, this.primary = true});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final fg = primary ? C.bg : C.text;
    return Press(
      onTap: onTap,
      radius: 28,
      child: AnimatedContainer(
        duration: kBase,
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: primary ? (onTap == null ? C.faint : C.primary) : C.surface,
          borderRadius: BorderRadius.circular(28),
          border: primary ? null : Border.all(color: C.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

/// A two-or-more way switch; the highlight slides under the chosen option. [position] may follow a PageView.
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.position, required this.onPick});
  final List<(IconData, String)> options;
  final double position; // 0..options.length-1, fractional while swiping
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: C.border),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: kBase,
                curve: kIn,
                left: position * w,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: C.raised,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: glow(C.primary, .6),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onPick(i);
                        },
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: AnimatedDefaultTextStyle(
                              duration: kBase,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: (position - i).abs() < .5 ? C.primary : C.muted,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(options[i].$1, size: 18, color: (position - i).abs() < .5 ? C.primary : C.muted),
                                  const SizedBox(width: 8),
                                  Text(options[i].$2),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A labelled group: quiet icon + name on the left, the current value in white on the right, then its controls.
class Section extends StatelessWidget {
  const Section({super.key, required this.icon, required this.label, this.value, required this.child, this.trailing});
  final IconData icon;
  final String label;
  final String? value;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: C.muted),
            const SizedBox(width: 8),
            Text(label, style: T.label),
            const Spacer(),
            if (value != null)
              Fade(
                value!,
                style: const TextStyle(color: C.primary, fontSize: 14, fontFeatures: tabular),
              ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

/// Shows or folds away its child: the height glides, the content fades; folded, it takes no room and no taps.
class Reveal extends StatelessWidget {
  const Reveal(this.visible, {super.key, required this.child});
  final bool visible;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: kBase,
    curve: kIn,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: kBase,
      switchInCurve: kIn,
      switchOutCurve: kOut,
      layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topCenter, children: [...prev, ?cur]),
      child: visible ? child : const SizedBox(width: double.infinity),
    ),
  );
}

/// A text that cross-fades to its new value in its own spot.
class Fade extends StatelessWidget {
  const Fade(this.text, {super.key, required this.style, this.align = TextAlign.start});
  final String text;
  final TextStyle style;
  final TextAlign align;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: kFast,
    switchInCurve: kIn,
    switchOutCurve: kOut,
    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.center, children: [...prev, ?cur]),
    child: Text(text, key: ValueKey(text), style: style, textAlign: align),
  );
}

/// A slider row: small grey label on the left.
class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });
  final String? label;
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Row(
      children: [
        if (label != null) SizedBox(width: 92, child: Text(label!, style: T.small)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: (v) {
              if (divisions != null) HapticFeedback.selectionClick();
              onChanged(v);
            },
          ),
        ),
      ],
    ),
  );
}

/// The on/off switch: a hairline track, the knob glides and lights up.
class GlowSwitch extends StatelessWidget {
  const GlowSwitch({super.key, required this.on, required this.onChanged});
  final bool on;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!on);
      },
      child: SizedBox(
        width: 64,
        height: 48,
        child: Center(
          child: AnimatedContainer(
            duration: kBase,
            curve: kIn,
            width: 48,
            height: 28,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: on ? C.raised : C.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? C.primary.withValues(alpha: .5) : C.border),
              boxShadow: on ? glow(C.primary, .7) : noGlow(),
            ),
            child: AnimatedAlign(
              duration: kBase,
              curve: kIn,
              alignment: on ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: kBase,
                width: 20,
                height: 20,
                decoration: BoxDecoration(shape: BoxShape.circle, color: on ? C.primary : C.muted),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// − value + ; holds its width, the value cross-fades.
class CountStepper extends StatelessWidget {
  const CountStepper({super.key, required this.text, this.onMinus, this.onPlus});
  final String text;
  final VoidCallback? onMinus, onPlus;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconBtn(Icons.remove_rounded, label: 'Mniej', onTap: onMinus, size: 20),
      SizedBox(
        width: 96,
        child: Fade(text, style: T.body, align: TextAlign.center),
      ),
      IconBtn(Icons.add_rounded, label: 'Więcej', onTap: onPlus, size: 20),
    ],
  );
}

/// The one bottom sheet: glass-dark surface, rounded top, a handle, safe for the keyboard.
Future<R?> showSheet<R>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<R>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black.withValues(alpha: .6),
  sheetAnimationStyle: const AnimationStyle(duration: kSlow, reverseDuration: kBase, curve: kIn, reverseCurve: kOut),
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: Container(
      decoration: const BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: C.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: C.faint, borderRadius: BorderRadius.circular(2)),
            ),
            Flexible(child: builder(ctx)),
          ],
        ),
      ),
    ),
  ),
);

/// Polish plural: 1 sygnał, 2-4 sygnały, 5+ sygnałów.
String plural(int n, String one, String few, String many) {
  if (n == 1) return '$n $one';
  final t = n % 10, h = n % 100;
  if (t >= 2 && t <= 4 && (h < 12 || h > 14)) return '$n $few';
  return '$n $many';
}
