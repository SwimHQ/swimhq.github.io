import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../open_club.dart';
import '../club_extras.dart';
import '../app.dart' show brandTheme;
import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../streak.dart';
import 'brand_parts.dart';
import 'common.dart';

/// The colours of one [FireLevel], from the back flames to the front ones.
class _Fire {
  const _Fire(this.back, this.middle, this.front, this.plate, this.height);
  final Color back;
  final Color middle;
  final Color front;

  /// Behind the name, top to bottom. Dark enough for white words.
  final List<Color> plate;

  /// How tall the front flames get.
  final double height;

  static _Fire of(FireLevel level) => switch (level) {
    FireLevel.blue => const _Fire(
      Color(0xFF12408F),
      Color(0xFF007BFF),
      Color(0xFF8BF3FF),
      [Color(0xFF0B1220), Color(0xFF0C2550)],
      34,
    ),
    FireLevel.blazing => const _Fire(
      Color(0xFF9A2A0E),
      Color(0xFFF97316),
      Color(0xFFFDE047),
      [Color(0xFF1F0D0A), Color(0xFF571A0B)],
      32,
    ),
    FireLevel.embers => const _Fire(
      Color(0xFF7F2410),
      Color(0xFFEA580C),
      Color(0xFFFBA94C),
      [Color(0xFF14161B), Color(0xFF261A17)],
      24,
    ),
    _ => const _Fire(Color(0xFF7F2410), Color(0xFFEA580C), Color(0xFFFBBF24), [
      Color(0xFF1B1210),
      Color(0xFF3E160C),
    ], 22),
  };
}

/// A swimmer's name with their streak under it. From [FireLevel.onFire] the
/// whole plate burns, and the fire grows with the streak. When it goes out,
/// embers glow for a while.
class FirePlate extends StatefulWidget {
  const FirePlate({
    super.key,
    required this.streak,
    required this.ownPage,
    this.beside = false,
    required this.child,
  });

  /// Null until it has loaded, or with streaks off: only the name shows.
  final Streak? streak;

  /// The swimmer's own page, not a parent's.
  final bool ownPage;

  /// Next to another card: always a card itself, without space around it,
  /// and the words stay in the middle when it is made taller.
  final bool beside;

  /// The name and details.
  final Widget child;

  @override
  State<FirePlate> createState() => _FirePlateState();
}

class _FirePlateState extends State<FirePlate> {
  /// Keeps the name as it is when the plate catches fire.
  final _name = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final streak = widget.streak ?? const Streak();
    final days = streak.days;
    final name = KeyedSubtree(key: _name, child: widget.child);
    final level = streak.level;
    final around = widget.beside
        ? EdgeInsets.zero
        : const EdgeInsets.fromLTRB(16, 16, 16, 0);
    if (level == FireLevel.none) {
      final plain = Padding(
        padding: widget.beside ? const EdgeInsets.all(14) : around,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            name,
            // Only the swimmer is told how to start one.
            if (widget.streak != null && (widget.ownPage || days > 0))
              _StreakLine(
                level: level,
                text: days == 0
                    ? 'Come on time ${FireLevel.onFire.days} training days in '
                          'a row and your name catches fire'
                    : '${streakText(days)}, ${nextFireText(streak)}',
              ),
          ],
        ),
      );
      return widget.beside
          ? Card(margin: EdgeInsets.zero, child: plain)
          : plain;
    }
    final fire = _Fire.of(level);
    final embers = level == FireLevel.embers;
    return Padding(
      padding: around,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: fire.middle.withValues(alpha: embers ? 0.2 : 0.45),
              blurRadius: 14,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: fire.plate,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: _Flames(fire: fire, embers: embers),
                ),
                // White words, in light mode too.
                Theme(
                  data: brandTheme(Brightness.dark),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                      // The bright flames stay under the words.
                      padding: EdgeInsets.fromLTRB(14, 14, 14, fire.height),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          name,
                          const SizedBox(height: 6),
                          _StreakLine(
                            level: level,
                            text: !embers
                                ? '${level.title}: ${streakText(days)}'
                                : '${widget.ownPage ? 'Your best' : 'Best'} '
                                      'streak: ${streak.best} days',
                            more: embers
                                ? 'Come on time to the next training to '
                                      'relight it!'
                                : nextFireText(streak),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The streak in words. Tapping it explains how it counts.
class _StreakLine extends StatelessWidget {
  const _StreakLine({required this.level, required this.text, this.more});
  final FireLevel level;
  final String text;
  final String? more;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final soft = Theme.of(context).colorScheme.onSurfaceVariant;
    final burning = level != FireLevel.none;
    return Semantics(
      button: true,
      hint: 'Explains how streaks count',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showStreakRule(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: tapHeight),
          child: Row(
            children: [
              Icon(
                Icons.local_fire_department,
                color: burning ? _Fire.of(level).front : soft,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: burning ? style.titleMedium : null),
                    if (more != null) Text(more!),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.info_outline, size: 20, color: soft),
            ],
          ),
        ),
      ),
    );
  }
}

/// Explains how streaks count.
Future<void> showStreakRule(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Training streak'),
    content: const SingleChildScrollView(child: Text(streakRule)),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);

/// A small flame with the number of days, beside a name in a list. Nothing
/// when the swimmer isn't on fire.
class StreakBadge extends StatelessWidget {
  const StreakBadge({super.key, required this.streak});
  final Streak streak;

  @override
  Widget build(BuildContext context) {
    final level = streak.level;
    if (level == FireLevel.none || level == FireLevel.embers) {
      return const SizedBox.shrink();
    }
    final c = BrandPalette.of(context);
    final colour = level == FireLevel.blue ? c.accent : c.warning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.local_fire_department, size: 20, color: colour),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            streakText(streak.days),
            style: Theme.of(context).textTheme.titleSmall!
                .copyWith(color: colour),
          ),
        ),
      ],
    );
  }
}

/// One swimmer's streak for coaches, on the swimmer's page. Takes no space
/// until there is a streak to show.
class SwimmerStreak extends StatefulWidget {
  const SwimmerStreak({super.key, required this.swimmerId});
  final String swimmerId;

  @override
  State<SwimmerStreak> createState() => _SwimmerStreakState();
}

class _SwimmerStreakState extends State<SwimmerStreak> {
  Streak _streak = const Streak();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await OpenClub.ready();
      if (!ClubExtras.shown.streaks) return;
      final today = dateOnly();
      final rows = await db.rpc(
        'swimmer_attendance',
        params: {
          'p_swimmer_id': widget.swimmerId,
          'p_from': dbDate(streakFrom(today)),
          'p_to': dbDate(today),
        },
      );
      final streak = attendanceStreak([
        for (final r in rows as List) AttendanceRecord.fromRow(r),
      ]);
      if (mounted) setState(() => _streak = streak);
    } catch (_) {
      // Only an extra: the page works without it.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_streak.days == 0) return const SizedBox.shrink();
    final level = _streak.level;
    final c = BrandPalette.of(context);
    return ListTile(
      leading: Icon(
        Icons.local_fire_department,
        color: switch (level) {
          FireLevel.none => null,
          FireLevel.blue => c.accent,
          _ => c.warning,
        },
      ),
      title: Text(streakText(_streak.days)),
      subtitle: Text(
        level == FireLevel.none
            ? 'Training streak'
            : 'Training streak: ${level.title.toLowerCase()}',
      ),
      trailing: const Icon(Icons.info_outline, size: 20),
      onTap: () => showStreakRule(context),
    );
  }
}

/// Flames along the bottom with sparks rising, or glowing [embers]. They hold still when the
/// device asks for less motion. Drawn here, so there is no picture to load.
class _Flames extends StatefulWidget {
  const _Flames({required this.fire, required this.embers});
  final _Fire fire;
  final bool embers;

  @override
  State<_Flames> createState() => _FlamesState();
}

class _FlamesState extends State<_Flames> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _time.value = 0;
    } else if (!_time.isAnimating) {
      _time.repeat();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  // Only the flames are drawn again for each frame, not the page around them.
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _FlamePainter(widget.fire, _time, widget.embers),
    ),
  );
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.fire, this.time, this.embers) : super(repaint: time);
  final _Fire fire;

  /// 0 to 1, then again from the start. Everything moves a whole number of
  /// times in it, so there is no jump.
  final Animation<double> time;
  final bool embers;

  @override
  bool shouldRepaint(_FlamePainter old) =>
      old.fire != fire || old.time != time || old.embers != embers;

  /// The same "random" number from 0 to 1 for the same [i], every frame.
  static double _random(int i) {
    final x = math.sin(i * 127.1 + 11.7) * 43758.5453;
    return x - x.floorToDouble();
  }

  double _wave(int times, double phase) =>
      math.sin((time.value * times + phase) * 2 * math.pi);

  @override
  void paint(Canvas canvas, Size size) {
    if (embers) {
      _coals(canvas, size);
      _sparks(canvas, size);
      return;
    }
    // The back flames may reach behind the words, so they stay dark.
    _row(canvas, size, fire.back, fire.height * 2.1, 40, 0);
    _row(canvas, size, fire.middle, fire.height * 0.95, 25, 100);
    _row(canvas, size, fire.front, fire.height * 0.5, 17, 200);
    _sparks(canvas, size);
  }

  /// One row of flames, each about [width] wide.
  void _row(
    Canvas canvas,
    Size size,
    Color colour,
    double height,
    double width,
    int seed,
  ) {
    final paint = Paint()..color = colour;
    final bottom = size.height;
    final count = (size.width / width).ceil() + 1;
    for (var i = 0; i <= count; i++) {
      final a = _random(seed + i * 3);
      final b = _random(seed + i * 3 + 1);
      final x = (i - 0.5 + (a - 0.5) * 0.5) * width;
      final flicker = 0.12 * _wave(3 + i % 3, a) + 0.08 * _wave(7, b);
      final h = height * (0.55 + 0.45 * b) * (0.8 + flicker);
      final sway = width * 0.22 * _wave(2 + i % 2, b);
      final half = width * 0.85;
      final tip = Offset(x + sway, bottom - h);
      canvas.drawPath(
        Path()
          ..moveTo(x - half, bottom)
          ..cubicTo(
            x - half * 0.9,
            bottom - h * 0.45,
            tip.dx - half * 0.1,
            bottom - h * 0.5,
            tip.dx,
            tip.dy,
          )
          ..cubicTo(
            tip.dx + half * 0.05,
            bottom - h * 0.6,
            x + half * 0.95,
            bottom - h * 0.5,
            x + half,
            bottom,
          )
          ..close(),
        paint,
      );
    }
  }

  /// Two rows of coals that glow brighter and dimmer, each in its own time.
  void _coals(Canvas canvas, Size size) {
    for (final (row, width) in const [(0, 26.0), (1, 30.0)]) {
      final count = (size.width / width).ceil() + 1;
      for (var i = 0; i < count; i++) {
        final seed = 400 + row * 200 + i * 3;
        final a = _random(seed);
        final b = _random(seed + 1);
        final glow = 0.5 + 0.5 * _wave(1 + i % 2, a);
        final coal = Rect.fromCenter(
          center: Offset(
            (i + (a - 0.5) * 0.4) * width,
            size.height - (row == 0 ? 11 : 1),
          ),
          width: width * (1.05 + 0.3 * b),
          height: 14 + 6 * a,
        );
        final colour = Color.lerp(
          const Color(0xFF3A1A12),
          fire.middle,
          glow * (0.45 + 0.55 * b),
        )!;
        canvas.drawOval(
          coal,
          Paint()
            ..shader = RadialGradient(
              colors: [
                Color.lerp(colour, fire.front, glow * 0.6)!,
                colour,
                const Color(0xFF1C1210),
              ],
              stops: const [0, 0.55, 1],
            ).createShader(coal),
        );
      }
    }
  }

  void _sparks(Canvas canvas, Size size) {
    final count = (size.width / (embers ? 70 : 28)).round();
    for (var i = 0; i < count; i++) {
      final a = _random(300 + i * 2);
      final b = _random(301 + i * 2);
      final up = (time.value * (1 + i % 2) + a) % 1;
      canvas.drawCircle(
        Offset(
          b * size.width + 5 * _wave(2, a),
          size.height - fire.height * 0.5 - up * size.height * 0.8,
        ),
        0.8 + a,
        // Faint, so they don't get in the way of the words.
        Paint()..color = fire.middle.withValues(alpha: 0.6 * (1 - up)),
      );
    }
  }
}
