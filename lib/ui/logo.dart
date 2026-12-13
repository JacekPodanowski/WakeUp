import 'package:flutter/material.dart';

import 'theme.dart';

/// The app's mark: an hourglass whose lower half melts and drips (`res/drawable/ic_hourglass.xml`, drawn here from the
/// same paths), then the name in a light weight with wide spacing.
class Logo extends StatelessWidget {
  const Logo({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Hourglass(height: 28),
      const SizedBox(width: 10),
      Text(
        'Wake Up',
        style: T.label.copyWith(color: C.primary, fontWeight: FontWeight.w300, fontSize: 16, letterSpacing: 3),
      ),
    ],
  );
}

class Hourglass extends StatelessWidget {
  const Hourglass({super.key, required this.height});
  final double height;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(height * 40 / 74, height), painter: const _HourglassPainter());
}

class _HourglassPainter extends CustomPainter {
  const _HourglassPainter();

  // the icon's 108 dp canvas, cropped to the drawing: x 34..74, y 24..98
  static final _glass = Path()
    ..moveTo(37, 27)
    ..lineTo(71, 27)
    ..moveTo(40, 27)
    ..cubicTo(40, 41, 51, 46, 51, 54)
    ..cubicTo(51, 62, 40, 66, 40, 75)
    ..moveTo(68, 27)
    ..cubicTo(68, 41, 57, 46, 57, 54)
    ..cubicTo(57, 62, 68, 66, 68, 75);
  static final _sand = Path()
    ..moveTo(45.5, 37)
    ..cubicTo(50, 40.5, 58, 40.5, 62.5, 37)
    ..cubicTo(61, 43, 56.5, 47, 54, 51)
    ..cubicTo(51.5, 47, 47, 43, 45.5, 37)
    ..close();
  static final _thread = Path()
    ..moveTo(54, 55)
    ..lineTo(54, 70);
  static final _melt = Path()
    ..moveTo(40, 74)
    ..cubicTo(46, 70, 62, 70, 68, 74)
    ..lineTo(68, 77)
    ..cubicTo(68, 80.5, 66.5, 82, 64, 82)
    ..cubicTo(62, 82, 61.8, 84, 61.8, 86.5)
    ..cubicTo(61.8, 89.2, 58.6, 89.2, 58.6, 86.5)
    ..cubicTo(58.6, 84.5, 57.8, 83, 55.5, 83)
    ..cubicTo(52.5, 83, 51.6, 85, 51.6, 89.5)
    ..cubicTo(51.6, 92.8, 47.4, 92.8, 47.4, 89.5)
    ..cubicTo(47.4, 85, 46.5, 82, 44, 82)
    ..cubicTo(41.5, 82, 40, 80.5, 40, 77)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / 74);
    canvas.translate(-34, -24);
    Paint line(double w, double a) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = C.primary.withValues(alpha: a);
    canvas.drawPath(_glass, line(2.6, 1));
    canvas.drawPath(_sand, Paint()..color = C.primary.withValues(alpha: .85));
    canvas.drawPath(_thread, line(1.2, .7));
    canvas.drawPath(_melt, Paint()..color = C.primary);
    canvas.drawCircle(const Offset(49.5, 95), 1.7, Paint()..color = C.primary);
  }

  @override
  bool shouldRepaint(_HourglassPainter old) => false;
}
