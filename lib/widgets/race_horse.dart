import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../playday.dart';

/// A cartoon horse running to the right. It wakes up, gets determined and
/// then strong as [mood] goes up. [stride] moves the legs: 0 to 1 is one
/// full step. Drawn here, so there is no picture to load.
class RaceHorse extends StatelessWidget {
  const RaceHorse({
    super.key,
    required this.mood,
    this.stride = 0,
    this.width = 76,
  });
  final HorseMood mood;
  final double stride;
  final double width;

  static const _size = Size(128, 100);

  /// How tall the horse is when it is [width] wide.
  static double heightFor(double width) => width * _size.height / _size.width;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, heightFor(width)),
    painter: _HorsePainter(
      mood,
      stride,
      Theme.of(context).brightness == Brightness.dark,
    ),
  );
}

class _HorsePainter extends CustomPainter {
  _HorsePainter(this.mood, this.stride, this.dark);
  final HorseMood mood;
  final double stride;
  final bool dark;

  @override
  bool shouldRepaint(_HorsePainter old) =>
      old.mood != mood || old.stride != stride || old.dark != dark;

  static const _coat = Color(0xFFB4672F);
  static const _coatFar = Color(0xFF8A4B20);
  static const _muzzle = Color(0xFFE3B283);
  static const _ink = Color(0xFF2B1810);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / RaceHorse._size.width);
    final sleepy = mood == HorseMood.sleepy;
    final running = mood.index >= HorseMood.determined.index;
    final strong = mood.index >= HorseMood.strong.index;
    final champion = mood == HorseMood.champion;
    final hair = champion
        ? const Color(0xFFF59E0B)
        : dark
        ? const Color(0xFF5B3520)
        : const Color(0xFF3F2415);

    Paint fill(Color c) => Paint()..color = c;
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Speed lines behind it.
    if (running) {
      final wind = line(
        dark ? const Color(0xFF64748B) : BrandColors.borderStrong,
        2.5,
      );
      for (final (y, x, long) in [(40.0, 0.0, 9.0), (58.0, 3.0, 13.0)]) {
        canvas.drawLine(Offset(x, y), Offset(x + long, y), wind);
      }
      if (strong) {
        canvas.drawLine(const Offset(2, 74), const Offset(18, 74), wind);
      }
    }

    // The far legs, then the near ones on top of the body.
    void leg(double x, double phase, Color colour) {
      final a = (stride + phase) * 2 * math.pi;
      final reach = switch (mood) {
        HorseMood.sleepy => 0.0,
        HorseMood.trotting => 7.0,
        _ => 14.0,
      };
      final swing = math.sin(a) * reach;
      final lift = math.max(0.0, math.cos(a)) * reach * 0.7;
      final hip = Offset(x, 62);
      final knee = Offset(x + swing * 0.75 + (running ? 2 : 0), 76 - lift * .3);
      final hoof = Offset(x + swing * 1.25, 91 - lift);
      final thick = strong ? 10.0 : 8.0;
      canvas.drawPath(
        Path()
          ..moveTo(hip.dx, hip.dy)
          ..quadraticBezierTo(knee.dx, knee.dy, hoof.dx, hoof.dy),
        line(colour, thick),
      );
      canvas.drawLine(
        hoof + const Offset(0, 1.5),
        hoof + const Offset(2.5, 1.5),
        line(_ink, thick - 0.5),
      );
    }

    leg(41, .55, _coatFar);
    leg(76, .3, _coatFar);

    // Tail: hangs when sleepy, flies when running.
    final tail = Path()..moveTo(33, 44);
    if (running) {
      tail
        ..cubicTo(22, 30, 14, 40, 8, 32)
        ..cubicTo(8, 46, 14, 50, 11, 58)
        ..cubicTo(20, 56, 26, 58, 34, 54);
    } else {
      tail
        ..cubicTo(20, 42, 20, 60, 16, 74)
        ..cubicTo(24, 74, 28, 64, 35, 54);
    }
    canvas.drawPath(tail..close(), fill(hair));

    // A sleepy head hangs lower.
    final headDrop = sleepy ? 9.0 : 0.0;

    // Body, chest and neck.
    final big = strong ? 2.5 : 0.0;
    canvas.drawPath(
      Path()
        ..addOval(
          Rect.fromCenter(
            center: const Offset(57, 54),
            width: 56 + big,
            height: 31 + big,
          ),
        )
        ..addOval(
          Rect.fromCircle(center: const Offset(76, 51), radius: 15 + big),
        ),
      fill(_coat),
    );
    canvas.drawPath(
      Path()
        ..moveTo(62, 44)
        ..quadraticBezierTo(76, 34, 80, 16 + headDrop)
        ..lineTo(101, 26 + headDrop)
        ..quadraticBezierTo(95, 40, 90, 56)
        ..close(),
      fill(_coat),
    );

    // Mane, in tufts down the back of the neck.
    final blow = running ? 6.0 : 0.0;
    for (final (x, y, r) in [
      (83.0, 10.0 + headDrop, 7.0),
      (77.0, 18.0 + headDrop, 7.5),
      (73.0, 27.0 + headDrop * .7, 7.5),
      (67.0, 36.0 + headDrop * .3, 7.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x + r, y - r)
          ..quadraticBezierTo(x - r, y - r, x - r - blow, y + r * .4)
          ..quadraticBezierTo(x, y + r * .6, x + r * .8, y + r)
          ..close(),
        fill(hair),
      );
    }

    leg(48, .05, _coat);
    leg(83, .8, _coat);

    if (strong) {
      // Muscles.
      final muscle = line(_coatFar, 2);
      canvas.drawArc(
        const Rect.fromLTWH(70, 46, 16, 16),
        .3,
        1.9,
        false,
        muscle,
      );
      canvas.drawArc(
        const Rect.fromLTWH(38, 46, 18, 18),
        .5,
        1.8,
        false,
        muscle,
      );
    }

    // Head.
    canvas.save();
    canvas.translate(0, headDrop);
    final ear = Path()
      ..moveTo(84, 10)
      ..lineTo(sleepy ? 78 : 88, sleepy ? 4 : -1)
      ..lineTo(94, 9)
      ..close();
    canvas.drawPath(ear, fill(_coat));
    canvas.drawPath(ear, line(_coat, 2));
    canvas.drawPath(
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(92, 20), radius: 13))
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(92, 14, 25, 20),
            const Radius.circular(9),
          ),
        ),
      fill(_coat),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(105, 16, 18, 20),
        const Radius.circular(9),
      ),
      fill(_muzzle),
    );
    canvas.drawCircle(const Offset(118, 22), 1.6, fill(_ink));

    // Forelock.
    canvas.drawPath(
      Path()
        ..moveTo(86, 5)
        ..quadraticBezierTo(98, 2, 101, 10)
        ..quadraticBezierTo(94, 9, 90, 13)
        ..close(),
      fill(hair),
    );

    // Eye.
    const eye = Offset(97, 18);
    if (sleepy) {
      canvas.drawArc(
        Rect.fromCenter(center: eye, width: 9, height: 7),
        .2,
        2.7,
        false,
        line(_ink, 2.2),
      );
    } else {
      canvas.drawCircle(eye, 5, fill(BrandColors.white));
      canvas.drawCircle(eye + const Offset(1.4, .4), 2.9, fill(_ink));
      canvas.drawCircle(
        eye + const Offset(2.4, -.8),
        1,
        fill(BrandColors.white),
      );
      if (running) {
        // The brow comes down: it means business.
        canvas.drawLine(
          const Offset(91, 11.5),
          const Offset(102, 15),
          line(_ink, 2.6),
        );
      }
    }

    // Mouth: flat, a smile, gritted teeth, then a big grin.
    switch (mood) {
      case HorseMood.sleepy:
        canvas.drawLine(
          const Offset(111, 31),
          const Offset(117, 31),
          line(_ink, 1.8),
        );
      case HorseMood.trotting:
        canvas.drawArc(
          const Rect.fromLTWH(107, 24, 11, 8),
          .4,
          2.2,
          false,
          line(_ink, 1.8),
        );
      case HorseMood.determined:
        final teeth = RRect.fromRectAndRadius(
          const Rect.fromLTWH(107, 27.5, 12, 5),
          const Radius.circular(2),
        );
        canvas.drawRRect(teeth, fill(BrandColors.white));
        canvas.drawRRect(teeth, line(_ink, 1.3));
        for (final x in [111.0, 115.0]) {
          canvas.drawLine(Offset(x, 28), Offset(x, 32), line(_ink, 1));
        }
      case HorseMood.strong || HorseMood.champion:
        final grin = Path()
          ..moveTo(105, 26)
          ..lineTo(119, 27)
          ..quadraticBezierTo(116, 36, 109, 34)
          ..quadraticBezierTo(105, 32, 105, 26)
          ..close();
        canvas.drawPath(grin, fill(BrandColors.white));
        canvas.drawPath(grin, line(_ink, 1.5));
    }

    if (mood == HorseMood.strong) {
      // A racer's headband.
      canvas.drawLine(
        const Offset(82, 13),
        const Offset(100, 8),
        line(BrandColors.action, 4),
      );
      canvas.drawPath(
        Path()
          ..moveTo(82, 13)
          ..lineTo(70, 9)
          ..moveTo(82, 13)
          ..lineTo(71, 16),
        line(BrandColors.action, 3.2),
      );
    }
    if (champion) {
      final crown = Path()
        ..moveTo(84, 7)
        ..lineTo(81, -8)
        ..lineTo(88, -2)
        ..lineTo(92, -11)
        ..lineTo(96, -2)
        ..lineTo(103, -7)
        ..lineTo(101, 7)
        ..close();
      canvas.drawPath(crown, fill(BrandColors.gold));
      canvas.drawPath(crown, line(const Color(0xFFB45309), 1.4));
    }
    canvas.restore();

    if (sleepy) {
      // "z z"
      final z = line(
        dark ? const Color(0xFF94A3B8) : BrandColors.fieldBorder,
        2,
      );
      for (final (x, y, s) in [(108.0, 14.0, 5.0), (116.0, 3.0, 7.0)]) {
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x + s, y)
            ..lineTo(x, y + s)
            ..lineTo(x + s, y + s),
          z,
        );
      }
    }
    canvas.restore();
  }
}
