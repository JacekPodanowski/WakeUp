import 'package:flutter/material.dart';

/// The Real Sites tool look (same values as RS Admin App): dark only, white accent, glow on what is active.
class C {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF0D0D0D);
  static const raised = Color(0xFF1A1A1A);
  static const border = Color(0x33B5B5B5);
  static const text = Color(0xFFDCDCDC);
  static const muted = Color(0xFF949494);
  static const faint = Color(0xFF4A4A4A);
  static const primary = Color(0xFFFFFFFF);
  static const danger = Color(0xFFE5484D);
  static const warning = Color(0xFFF5A524);
}

/// The double aura of everything active or pressed: a hairline ring plus a soft blur, in the element's own colour.
List<BoxShadow> glow([Color color = C.primary, double strength = 1]) => [
  BoxShadow(color: color.withValues(alpha: .2 * strength), spreadRadius: 1),
  BoxShadow(color: color.withValues(alpha: .12 * strength), blurRadius: 8),
];

/// The same layers at alpha 0, so a glow fades in and out instead of popping.
List<BoxShadow> noGlow([Color color = C.primary]) => [
  BoxShadow(color: color.withValues(alpha: 0), spreadRadius: 1),
  BoxShadow(color: color.withValues(alpha: 0), blurRadius: 8),
];

const kFast = Duration(milliseconds: 200);
const kBase = Duration(milliseconds: 300);
const kSlow = Duration(milliseconds: 500);
const kIn = Curves.easeOutCubic;
const kOut = Curves.easeInCubic;

const tabular = [FontFeature.tabularFigures()];

class T {
  static const huge = TextStyle(
    fontSize: 72,
    fontWeight: FontWeight.w200,
    color: C.primary,
    height: 1,
    fontFeatures: tabular,
    letterSpacing: -1,
  );
  static const big = TextStyle(
    fontSize: 40,
    fontWeight: FontWeight.w200,
    color: C.text,
    height: 1.05,
    fontFeatures: tabular,
  );
  static const title = TextStyle(fontSize: 20, fontWeight: FontWeight.w400, color: C.text);
  static const body = TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: C.text);
  static const label = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: C.muted);
  static const small = TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: C.muted, fontFeatures: tabular);
}

/// One page transition for the whole app: a fade with a short rise.
class FadeRiseTransitions extends PageTransitionsBuilder {
  const FadeRiseTransitions();
  @override
  Widget buildTransitions<R>(
    PageRoute<R> route,
    BuildContext context,
    Animation<double> a,
    Animation<double> b,
    Widget child,
  ) {
    final curved = CurvedAnimation(parent: a, curve: kIn, reverseCurve: kOut);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(curved),
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: .0).animate(CurvedAnimation(parent: b, curve: kIn)),
          child: child,
        ),
      ),
    );
  }
}

ThemeData buildTheme() => ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: C.bg,
  canvasColor: C.bg,
  colorScheme: const ColorScheme.dark(primary: C.primary, surface: C.surface, error: C.danger, onPrimary: C.bg),
  splashFactory: NoSplash.splashFactory,
  highlightColor: Colors.transparent,
  textTheme: Typography.whiteMountainView.apply(bodyColor: C.text, displayColor: C.text),
  tooltipTheme: const TooltipThemeData(
    decoration: BoxDecoration(color: C.raised, borderRadius: BorderRadius.all(Radius.circular(8))),
    textStyle: TextStyle(color: C.text, fontSize: 13),
  ),
  sliderTheme: SliderThemeData(
    trackHeight: 2,
    activeTrackColor: C.primary,
    inactiveTrackColor: C.faint,
    thumbColor: C.primary,
    overlayColor: C.primary.withValues(alpha: .08),
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7, elevation: 0, pressedElevation: 0),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
    trackShape: const RoundedRectSliderTrackShape(),
    showValueIndicator: ShowValueIndicator.never,
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: C.primary,
    selectionColor: Color(0x55FFFFFF),
    selectionHandleColor: C.primary,
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeRiseTransitions()}),
);
