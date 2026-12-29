import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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
    _ => const _Fire(Color(0xFF7F2410), Color(0xFFEA580C), Color(0xFFFBBF24), [
      Color(0xFF1B1210),
      Color(0xFF3E160C),
    ], 22),
  };
}

/// A swimmer's name with their streak under it. From [FireLevel.onFire] the
/// whole plate burns, and the fire grows with the streak.
class FirePlate extends StatefulWidget {
  const FirePlate({
    super.key,
    required this.streak,
    required this.ownPage,
    required this.child,
  });

  /// Null until it has loaded: only the name shows.
  final int? streak;

  /// The swimmer's own page, not a parent's.
  final bool ownPage;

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
    final days = widget.streak ?? 0;
    final name = KeyedSubtree(key: _name, child: widget.child);
    final level = FireLevel.of(days);
    if (level == FireLevel.none) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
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
                    : '${streakText(days)}, ${nextFireText(days)}',
              ),
          ],
        ),
      );
    }
    final fire = _Fire.of(level);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: fire.middle.withValues(alpha: 0.45),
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
              children: [
                Positioned.fill(child: _Flames(fire: fire)),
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
                            text: '${level.title}: ${streakText(days)}',
                            more: nextFireText(days),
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
  final int streak;

  @override
  Widget build(BuildContext context) {
    final level = FireLevel.of(streak);
    if (level == FireLevel.none) return const SizedBox.shrink();
    final c = BrandPalette.of(context);
    final colour = level == FireLevel.blue ? c.accent : c.warning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.local_fire_department, size: 20, color: colour),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            streakText(streak),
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
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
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
    if (_streak == 0) return const SizedBox.shrink();
    final level = FireLevel.of(_streak);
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
      title: Text(streakText(_streak)),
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

/// Flames along the bottom with sparks rising. They hold still when the
/// device asks for less motion. Drawn here, so there is no picture to load.
class _Flames extends StatefulWidget {
  const _Flames({required this.fire});
  final _Fire fire;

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
    child: CustomPaint(painter: _FlamePainter(widget.fire, _time)),
  );
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.fire, this.time) : super(repaint: time);
  final _Fire fire;

  /// 0 to 1, then again from the start. Everything moves a whole number of
  /// times in it, so there is no jump.
  final Animation<double> time;

  @override
  bool shouldRepaint(_FlamePainter old) => old.fire != fire || old.time != time;

  /// The same "random" number from 0 to 1 for the same [i], every frame.
  static double _random(int i) {
    final x = math.sin(i * 127.1 + 11.7) * 43758.5453;
    return x - x.floorToDouble();
  }

  double _wave(int times, double phase) =>
      math.sin((time.value * times + phase) * 2 * math.pi);

  @override
  void paint(Canvas canvas, Size size) {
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

  void _sparks(Canvas canvas, Size size) {
    final count = (size.width / 28).round();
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
