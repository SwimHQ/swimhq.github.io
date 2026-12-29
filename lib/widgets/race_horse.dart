import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../playday.dart';

/// A cartoon horse running to the right. It wakes up, gets determined and
/// then strong as [mood] goes up, and runs faster too: it sleepwalks, trots,
/// then gallops. It stands still when [moving] is false or the device asks for
/// less motion. Drawn here, so there is no picture to load.
class RaceHorse extends StatefulWidget {
  const RaceHorse({
    super.key,
    required this.mood,
    this.moving = true,
    this.width = 76,
  });
  final HorseMood mood;
  final bool moving;
  final double width;

  static const _size = Size(128, 100);

  /// How tall the horse is when it is [width] wide.
  static double heightFor(double width) => width * _size.height / _size.width;

  @override
  State<RaceHorse> createState() => _RaceHorseState();
}

class _RaceHorseState extends State<RaceHorse>
    with SingleTickerProviderStateMixin {
  /// 0 to 1 is one full step.
  late final _stride = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(RaceHorse old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood || old.moving != widget.moving) _run();
  }

  void _run() {
    if (!widget.moving || MediaQuery.disableAnimationsOf(context)) {
      _stride.value = 0;
      return;
    }
    // Carries on from where the legs are now.
    _stride.repeat(
      period: Duration(
        milliseconds: switch (widget.mood) {
          HorseMood.sleepy => 1400,
          HorseMood.trotting => 800,
          HorseMood.determined => 620,
          HorseMood.strong => 540,
          HorseMood.champion => 460,
        },
      ),
    );
  }

  @override
  void dispose() {
    _stride.dispose();
    super.dispose();
  }

  @override
  // Only the horse is drawn again for each frame, not the page around it.
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(widget.width, RaceHorse.heightFor(widget.width)),
      painter: _HorsePainter(
        widget.mood,
        _stride,
        Theme.of(context).brightness == Brightness.dark,
      ),
    ),
  );
}

class _HorsePainter extends CustomPainter {
  _HorsePainter(this.mood, this.stride, this.dark) : super(repaint: stride);
  final HorseMood mood;
  final Animation<double> stride;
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

    final step = stride.value;
    // Goes from -1 to 1 and back, [times] in every step.
    double wave(double phase, [int times = 1]) =>
        math.sin((step * times + phase) * 2 * math.pi);

    Paint fill(Color c) => Paint()..color = c;
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (running) {
      // Wind rushing past, and dust from the hooves. Both fade in and out, so
      // that nothing jumps when the step starts again.
      final wind = dark ? const Color(0xFF94A3B8) : BrandColors.borderStrong;
      for (final (y, phase, long) in [
        (36.0, 0.0, 10.0),
        (54.0, .4, 14.0),
        if (strong) (70.0, .7, 16.0),
      ]) {
        final t = (step + phase) % 1;
        final x = 14 - 26 * t;
        canvas.drawLine(
          Offset(x, y),
          Offset(x + long, y),
          line(wind.withValues(alpha: math.sin(t * math.pi)), 2.5),
        );
      }
      for (final phase in [.1, .6]) {
        final t = (step + phase) % 1;
        canvas.drawCircle(
          Offset(26 - 24 * t, 90 - 7 * t),
          2 + 3.5 * t,
          fill(wind.withValues(alpha: .7 * math.sin(t * math.pi))),
        );
      }
    }

    // The body goes up and down, and a galloping one rocks as well.
    final bob = switch (mood) {
      HorseMood.sleepy => .8 * wave(0, 2),
      HorseMood.trotting => 1.8 * wave(0, 2),
      _ => 3 * wave(.1),
    };
    final rock = running ? .06 * wave(.35) : 0.0;
    const middle = Offset(60, 54);
    Offset onBody(double x, double y) {
      final d = Offset(x, y) - middle;
      return middle +
          Offset(
            d.dx * math.cos(rock) - d.dy * math.sin(rock),
            d.dx * math.sin(rock) + d.dy * math.cos(rock) - bob,
          );
    }

    void moveWithBody() {
      canvas.translate(middle.dx, middle.dy - bob);
      canvas.rotate(rock);
      canvas.translate(-middle.dx, -middle.dy);
    }

    // How far a hoof reaches, how high it lifts, and how much of the step it
    // is on the ground.
    final (reach, lift, down) = switch (mood) {
      HorseMood.sleepy => (7.0, 4.0, .6),
      HorseMood.trotting => (13.0, 11.0, .5),
      _ => (20.0, 15.0, .4),
    };

    // A hoof pushes back along the ground, then swings forward through the
    // air. The joint in between bends forward on a front leg and back on a
    // hind leg.
    void leg(double x, double phase, Color colour, {required bool front}) {
      final t = (step + phase) % 1;
      final hip = onBody(x, 60);
      final double along, up;
      if (t < down) {
        along = 1 - 2 * t / down;
        up = 0;
      } else {
        final air = (t - down) / (1 - down);
        along = -math.cos(air * math.pi);
        up = math.sin(air * math.pi) * lift;
      }
      const bone = 17.0;
      var way = Offset(x + along * reach + (front ? 2 : -2), 90 - up) - hip;
      // No longer than the leg is.
      if (way.distance > bone * 1.98) way *= bone * 1.98 / way.distance;
      final long = way.distance;
      final bend = math.sqrt(bone * bone - long * long / 4);
      final side = Offset(way.dy, -way.dx) / long * (front ? bend : -bend);
      final joint = hip + way / 2 + side;
      final hoof = hip + way;
      final thick = strong ? 10.0 : 8.5;
      canvas.drawLine(hip, joint, line(colour, thick + 1.5));
      canvas.drawLine(joint, hoof, line(colour, thick - 1.5));
      canvas.drawLine(
        hoof + const Offset(0, 1.5),
        hoof + const Offset(2.5, 1.5),
        line(_ink, thick - 1),
      );
    }

    // Walking: one leg after the other. Trotting: opposite corners together.
    // Galloping: the hind legs push, then the front ones reach.
    final (hindNear, hindFar, frontNear, frontFar) = switch (mood) {
      HorseMood.sleepy => (0.0, .5, .75, .25),
      HorseMood.trotting => (0.0, .5, .5, 0.0),
      _ => (0.0, .12, .5, .62),
    };

    leg(41, hindFar, _coatFar, front: false);
    leg(76, frontFar, _coatFar, front: true);

    canvas.save();
    moveWithBody();

    // Tail: hangs when sleepy, flies when running.
    final flick = (running ? 3.0 : 1.5) * wave(.2);
    final tail = Path()..moveTo(33, 44);
    if (running) {
      tail
        ..cubicTo(22, 30 - flick, 14, 40 - flick, 6, 33 + flick * 2)
        ..cubicTo(7, 46 + flick, 13, 50 + flick, 9, 58 + flick * 2)
        ..cubicTo(20, 56 + flick, 26, 58, 34, 54);
    } else {
      tail
        ..cubicTo(20, 42, 20 - flick, 60, 16 - flick * 2, 74)
        ..cubicTo(24 - flick * 2, 74, 28 - flick, 64, 35, 54);
    }
    canvas.drawPath(tail..close(), fill(hair));

    // A sleepy head hangs lower.
    final headDrop = sleepy ? 9.0 + wave(.1) : 0.0;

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
    final blow = running ? 6 + 2.5 * wave(.6) : 1 + wave(.6);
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

    // The hooves stay on the ground, whatever the body does.
    canvas.restore();
    leg(48, hindNear, _coat, front: false);
    leg(83, frontNear, _coat, front: true);
    canvas.save();
    moveWithBody();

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
