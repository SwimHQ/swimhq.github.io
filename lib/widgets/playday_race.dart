import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../models.dart';
import '../playday.dart';
import 'brand_parts.dart';
import 'common.dart';
import 'dashboard_cards.dart' show SideBySide, sideBySideWidth;
import 'race_horse.dart';

/// The race on these swimmers' pages. Empty when their groups aren't in the
/// game, or its SQL update hasn't been run yet.
Future<List<Playday>> loadRace(List<Swimmer> swimmers) async => mergeRaces(
  await Future.wait([
    for (final s in swimmers)
      () async {
        try {
          final rows = await db.rpc(
            'swimmer_playday',
            params: {'p_swimmer_id': s.id},
          );
          return [for (final r in rows as List) Playday.fromRow(r)];
        } catch (_) {
          return const <Playday>[];
        }
      }(),
  ]),
);

/// The ids of a club's swimmers who also train with another club. Null when
/// they can't be read (the SQL update hasn't been run).
Future<Set<String>?> loadTrainingElsewhere(String clubId) async {
  try {
    final rows = await selectAllRows(
      () => db
          .from('training_elsewhere')
          .select('swimmer_id')
          .eq('club_id', clubId)
          .order('swimmer_id'),
    );
    return {for (final r in rows) r['swimmer_id'] as String};
  } catch (_) {
    return null;
  }
}

/// Marks a swimmer as training with another club, or takes that off.
Future<bool> setTrainsElsewhere(
  BuildContext context,
  Swimmer swimmer,
  bool on,
) => runAction(
  context,
  () => db.rpc(
    'set_training_elsewhere',
    params: {'p_swimmer_id': swimmer.id, 'p_on': on},
  ),
  done: on
      ? '${swimmer.firstName} no longer counts in the attendance totals.'
      : '${swimmer.firstName} counts in the attendance totals again.',
);

/// The very top of the swimmers' Home (not the parents'): the race to a relay /
/// playday on Saturday, then the swimmer's [name]. On wide screens they are
/// next to each other. Only the name shows when there is no race.
class PlaydayRace extends StatefulWidget {
  const PlaydayRace({super.key, required this.swimmers, required this.name});
  final List<Swimmer> swimmers;

  /// Draws the name plate; `beside` when it is next to the race.
  final Widget Function(bool beside) name;

  @override
  State<PlaydayRace> createState() => _PlaydayRaceState();
}

class _PlaydayRaceState extends State<PlaydayRace> {
  List<Playday> _race = const [];

  /// Keep both as they are when they move next to each other.
  final _raceKey = GlobalKey();
  final _nameKey = GlobalKey();

  static String _who(PlaydayRace w) =>
      [for (final s in w.swimmers) '${s.id} ${s.currentGroupId}'].join(',');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PlaydayRace old) {
    super.didUpdateWidget(old);
    if (_who(old) != _who(widget)) _load();
  }

  Future<void> _load() async {
    final who = _who(widget);
    final race = await loadRace(widget.swimmers);
    if (mounted && who == _who(widget)) setState(() => _race = race);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const sides = 16.0;
      final beside =
          _race.isNotEmpty && box.maxWidth - 2 * sides >= sideBySideWidth;
      final name = KeyedSubtree(key: _nameKey, child: widget.name(beside));
      if (_race.isEmpty) return name;
      final race = PlaydayRaceCard(
        key: _raceKey,
        race: _race,
        swimmerGroupIds: {for (final s in widget.swimmers) ?s.currentGroupId},
      );
      const padding = EdgeInsets.fromLTRB(sides, 12, sides, 0);
      return beside
          ? SideBySide(
              padding: padding,
              sameHeight: true,
              left: race,
              right: name,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: padding, child: race),
                name,
              ],
            );
    },
  );
}

/// One lane for each team, with its horse running to the finish line. The
/// swimmer's own team stands out.
class PlaydayRaceCard extends StatelessWidget {
  const PlaydayRaceCard({
    super.key,
    required this.race,
    this.swimmerGroupIds = const {},
  });
  final List<Playday> race;

  /// The groups of the swimmers whose page this is.
  final Set<String> swimmerGroupIds;

  @override
  Widget build(BuildContext context) {
    final own = [
      for (final p in race)
        if (p.isOwn) p,
    ];
    final text = Theme.of(context).textTheme;
    final racing = race.any((p) => !p.alwaysFun);
    return TitledCard(
      title: racing ? 'Race to Saturday playday' : 'Fun Saturday',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final p in own) ...[
            const SizedBox(height: 2),
            Text(
              '${own.length > 1 ? '${p.names}: ' : ''}'
              '${p.message(groupId: p.groupIds.where(swimmerGroupIds.contains).firstOrNull)}',
              style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
          for (final p in race) ...[
            const SizedBox(height: 8),
            _Lane(
              playday: p,
              // Only worth pointing out when there are others.
              own: p.isOwn && race.length > 1,
            ),
          ],
          if (racing) ...[
            const SizedBox(height: 8),
            Text(
              'Everyone\'s attendance from Monday to Friday, added up.',
              style: smallPrint(context)
                  .copyWith(color: BrandPalette.of(context).secondaryText),
            ),
          ],
        ],
      ),
    );
  }
}

class _Lane extends StatelessWidget {
  const _Lane({required this.playday, required this.own});
  final Playday playday;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final p = playday;
    final percent = p.alwaysFun ? 100 : p.percent ?? 0;
    final still = MediaQuery.disableAnimationsOf(context);
    final score = p.alwaysFun
        ? 'Every week'
        : p.percent == null
        ? 'Not started'
        : '${p.percent}%';
    return Semantics(
      container: true,
      label:
          '${own ? 'Your team, ' : ''}${p.names}: $score.'
          '${p.alwaysFun ? '' : ' Finish line at ${p.goal}%.'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: own ? c.blueTint : c.background,
          borderRadius: BorderRadius.circular(BrandRadius.md),
          border: Border.all(
            color: own ? c.accent : c.border,
            width: own ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: p.names),
                        if (own)
                          TextSpan(
                            text: '  Your team',
                            style: text.labelMedium!.copyWith(color: c.accent),
                          ),
                      ],
                    ),
                    style: text.titleSmall,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  score,
                  style: p.percent == null || p.alwaysFun
                      ? text.titleSmall!.copyWith(color: c.secondaryText)
                      : text.titleMedium!.copyWith(
                          fontWeight: FontWeight.w700,
                          color: p.isPlayday ? c.success : c.text,
                        ),
                ),
              ],
            ),
            TweenAnimationBuilder<double>(
              tween: Tween(
                begin: still ? percent.toDouble() : 0,
                end: percent.toDouble(),
              ),
              duration: Duration(milliseconds: still ? 0 : 500 + percent * 14),
              curve: Curves.easeOut,
              builder: (context, at, _) => _Track(
                at: at,
                goal: p.alwaysFun ? null : p.goal,
                horseWidth: own || playday.isOwn ? 84 : 68,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ground from 0 to 100% with the horse at [at] and the finish line at
/// [goal] (null: no finish line).
class _Track extends StatelessWidget {
  const _Track({
    required this.at,
    required this.goal,
    required this.horseWidth,
  });
  final double at;
  final int? goal;
  final double horseWidth;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final horseHeight = RaceHorse.heightFor(horseWidth);
    final goal = this.goal;
    const ground = 8.0;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final nose = w * at / 100;
              return SizedBox(
                // Room for the crown and the flag.
                height: horseHeight + 14,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: at / 100,
                        minHeight: ground,
                        borderRadius: BorderRadius.circular(ground / 2),
                        backgroundColor: c.borderStrong,
                        color: goal == null || at >= goal
                            ? c.success
                            : c.accent,
                      ),
                    ),
                    if (goal != null)
                      Positioned(
                        left: w * goal / 100 - 1.5,
                        bottom: 0,
                        child: CustomPaint(
                          size: Size(22, horseHeight + 10),
                          painter: _FlagPainter(c.text, c.surface),
                        ),
                      ),
                    Positioned(
                      // The nose is at the percentage, but the horse stays on
                      // the track.
                      left: (nose - horseWidth).clamp(0, w - horseWidth),
                      bottom: ground - 3,
                      child: RaceHorse(
                        mood: horseMood(at, goal ?? 60),
                        // Nobody has come yet: it waits at the start.
                        moving: at > 0,
                        width: horseWidth,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (goal != null) ...[
            const SizedBox(height: 2),
            Align(
              // Centred under the finish line.
              alignment: Alignment(goal / 50 - 1, 0),
              child: Text('Finish $goal%', style: text.labelMedium),
            ),
          ],
        ],
      ),
    );
  }
}

/// A pole with a black and white finish flag.
class _FlagPainter extends CustomPainter {
  _FlagPainter(this.ink, this.paper);
  final Color ink;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = Paint()..color = ink;
    canvas.drawRect(Rect.fromLTWH(0, 0, 3, size.height), dark);
    const flag = Rect.fromLTWH(3, 0, 19.2, 14.4);
    canvas.drawRect(flag, Paint()..color = paper);
    const s = 4.8;
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 4; col++) {
        if ((row + col).isEven) {
          canvas.drawRect(Rect.fromLTWH(3 + col * s, row * s, s, s), dark);
        }
      }
    }
    canvas.drawRect(
      flag,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_FlagPainter old) => old.ink != ink || old.paper != paper;
}

/// On a swimmer's page, for coaches: whether they also train with another
/// club. Shows nothing until its SQL update has been run.
class TrainsElsewhereSwitch extends StatefulWidget {
  const TrainsElsewhereSwitch({
    super.key,
    required this.clubId,
    required this.swimmer,
  });
  final String clubId;
  final Swimmer swimmer;

  @override
  State<TrainsElsewhereSwitch> createState() => _TrainsElsewhereSwitchState();
}

class _TrainsElsewhereSwitchState extends State<TrainsElsewhereSwitch> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await loadTrainingElsewhere(widget.clubId);
    if (mounted) setState(() => _on = all?.contains(widget.swimmer.id));
  }

  @override
  Widget build(BuildContext context) {
    final on = _on;
    if (on == null) return const SizedBox.shrink();
    return SwitchListTile(
      title: const Text('Trains with another club'),
      subtitle: const Text(
        'Keeps their own attendance, but isn\'t in the attendance totals, the '
        'attendance report or the Saturday playday race. Only coaches see '
        'this.',
      ),
      value: on,
      onChanged: (v) async {
        if (await setTrainsElsewhere(context, widget.swimmer, v) && mounted) {
          setState(() => _on = v);
        }
      },
    );
  }
}
