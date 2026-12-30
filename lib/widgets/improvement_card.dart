import 'package:material_ui/material_ui.dart';

import '../season_rules.dart';
import '../improvement_rule.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import 'common.dart';
import 'place_badge.dart';

/// "12.34", "8" (no ".00" on whole numbers).
String improvementTotal(double p) =>
    p == p.roundToDouble() ? '${p.round()}' : p.toStringAsFixed(2);

/// A swimmer's improvement points this season, from their own times.
Future<SeasonImprovement> loadSeasonImprovement(
  String swimmerId,
  String clubId,
) async {
  final seasons = await SeasonRules.setting.load(clubId);
  final season = seasons.seasonOf();
  // Same swims as the leaderboard: official times (coach-entered or
  // uploaded) in this club, this season.
  final (rule, rows) = await (
    loadImprovementRule(clubId),
    selectAllRows(
      () => db
          .from('swim_results')
          .select(
            'id, course, stroke, distance, time_cs, seed_cs, meet_name, '
            'swim_date',
          )
          .eq('swimmer_id', swimmerId)
          .eq('club_id', clubId)
          .inFilter('source', const ['manual', 'import'])
          .gte('swim_date', dbDate(seasons.firstDay(season)))
          .lte('swim_date', dbDate(seasons.lastDay(season)))
          .order('id'),
    ),
  ).wait;
  return SeasonImprovement([
    for (final r in rows)
      ImprovedSwim(
        event: SwimEvent(r['stroke'] as String, (r['distance'] as num).toInt()),
        course: r['course'] as String,
        meetName: r['meet_name'] as String? ?? '',
        date: DateTime.parse(r['swim_date'] as String),
        seedCs: (r['seed_cs'] as num?)?.toInt() ?? 0,
        timeCs: (r['time_cs'] as num).toInt(),
        pointsX100: rule.pointsX100(
          (r['seed_cs'] as num?)?.toInt(),
          (r['time_cs'] as num).toInt(),
          (r['distance'] as num).toInt(),
        ),
      ),
  ], rule: rule);
}

/// A swimmer's own improvement points this season and
/// the 3 swims that earned the most, using the Most improved
/// leaderboard's rule. It reads the swimmer's own times, so it works
/// even when the club hides names on the leaderboards.
class ImprovementCard extends StatefulWidget {
  const ImprovementCard({
    super.key,
    required this.swimmerId,
    required this.clubId,
    this.heading = 'Your improvement points',
  });
  final String swimmerId;
  final String clubId;
  final String heading;

  @override
  State<ImprovementCard> createState() => _ImprovementCardState();
}

class _ImprovementCardState extends State<ImprovementCard>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _data = _load();

  late Future<SeasonImprovement> _data = _load();

  Future<SeasonImprovement> _load() =>
      loadSeasonImprovement(widget.swimmerId, widget.clubId);

  @override
  void didUpdateWidget(ImprovementCard old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId || old.clubId != widget.clubId) {
      _data = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: FutureBuilder<SeasonImprovement>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(widget.heading, style: text.titleMedium),
                      ),
                      if (data != null)
                        HelpLink(
                          label: 'How it counts',
                          title: 'Improvement points',
                          message:
                              'Every swim faster than its seed time earns '
                              'points: ${data.rule.inWords} '
                              '${data.rule.example}',
                        ),
                    ],
                  ),
                ),
                if (data == null)
                  LoadState(
                    error: snapshot.error,
                    onRetry: () => setState(() => _data = _load()),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          improvementTotal(data.total),
                          style: text.displaySmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '${data.total == 1 ? 'point' : 'points'} '
                            'this season (${SeasonRules.shown.since})\n'
                            '${data.swims.length} faster '
                            '${data.swims.length == 1 ? 'swim' : 'swims'} '
                            'than seed',
                            style: text.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (data.swims.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Text(
                        'No points yet this season. Swim faster than your '
                        'seed time at a meet to earn some.',
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        'Most improved swims',
                        style: text.titleSmall,
                      ),
                    ),
                    for (final (i, s) in data.top().indexed)
                      ListTile(
                        dense: true,
                        leading: PlaceBadge(i + 1),
                        title: Text(
                          '${s.event.label} ${s.course.toUpperCase()}   '
                          '${formatSwimTime(s.seedCs)} → '
                          '${formatSwimTime(s.timeCs)}',
                        ),
                        subtitle: Text(
                          '${tidyMeetName(s.meetName)}  ·  '
                          '${formatDate(s.date)}',
                        ),
                        trailing: Text(
                          '+${formatPoints(s.points)}',
                          style: text.titleSmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
