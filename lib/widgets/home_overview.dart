import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'child_summary_card.dart';
import 'common.dart';
import 'improvement_card.dart';
import 'swimmer_events.dart';

/// The heart of the Home tab for one swimmer: next training, next meet,
/// two numbers and the latest best time. Swimmers ([ownPage]) see their
/// improvement points next to their attendance; parents see this week's
/// attendance. Tapping something opens its tab.
class HomeOverview extends StatefulWidget {
  const HomeOverview({
    super.key,
    required this.swimmer,
    required this.clubId,
    required this.ownPage,
    required this.onSchedule,
    required this.onTimes,
  });
  final Swimmer swimmer;
  final String clubId;
  final bool ownPage;

  /// Opens the Schedule tab.
  final VoidCallback onSchedule;

  /// Opens the Times tab.
  final VoidCallback onTimes;

  @override
  State<HomeOverview> createState() => _HomeOverviewState();
}

class _HomeOverviewState extends State<HomeOverview> {
  late Future<(ChildSummary, SwimResult?, SeasonImprovement?)> _data = _load();

  Future<(ChildSummary, SwimResult?, SeasonImprovement?)> _load() async {
    final id = widget.swimmer.id;
    // Started together, so the page only waits for the slowest one.
    final summary = loadChildSummary(id);
    final times = db
        .from('swim_results')
        .select(swimResultColumns)
        .eq('swimmer_id', id)
        .then(
          (rows) => latestBest([for (final r in rows) SwimResult.fromRow(r)]),
        );
    final Future<SeasonImprovement?> points = widget.ownPage
        ? loadSeasonImprovement(id, widget.clubId)
        : Future.value();
    final results = await Future.wait<Object?>([summary, times, points]);
    return (
      results[0] as ChildSummary,
      results[1] as SwimResult?,
      results[2] as SeasonImprovement?,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() => _data = _load()),
          );
        }
        final (summary, best, points) = data;
        return HomeOverviewView(
          summary: summary,
          best: best,
          points: points,
          onSchedule: widget.onSchedule,
          onTimes: widget.onTimes,
        );
      },
    );
  }
}

/// [HomeOverview] once everything is loaded.
class HomeOverviewView extends StatelessWidget {
  const HomeOverviewView({
    super.key,
    required this.summary,
    required this.best,
    required this.points,
    required this.onSchedule,
    required this.onTimes,
  });
  final ChildSummary summary;
  final SwimResult? best;

  /// Null for parents: this week's attendance shows instead.
  final SeasonImprovement? points;
  final VoidCallback onSchedule;
  final VoidCallback onTimes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final training = summary.nextTraining;
    final meet = summary.nextMeet;
    final best = this.best;
    final points = this.points;
    final where = [?training?.venue, ?training?.sessionNotes].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.pool, color: scheme.primary),
                  title: const Text('Next training'),
                  subtitle: Text(
                    [
                      nextTrainingText(training),
                      if (where.isNotEmpty) where,
                    ].join('\n'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onSchedule,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.emoji_events, color: scheme.primary),
                  title: const Text('Next meet'),
                  subtitle: Text(nextMeetText(meet)),
                  trailing: meet == null
                      ? null
                      : const Icon(Icons.chevron_right),
                  onTap: meet == null
                      ? null
                      : () => showEventDetails(context, meet),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          StatRow(
            left: StatTile(
              value: summary.seasonPercent == null
                  ? '–'
                  : '${summary.seasonPercent}%',
              label: 'Attendance this season',
              onTap: onSchedule,
            ),
            right: points == null
                ? StatTile(
                    value: summary.week,
                    label: 'Attended this week',
                    onTap: onSchedule,
                  )
                : StatTile(
                    value: improvementTotal(points.total),
                    label: 'Improvement points',
                    onTap: onTimes,
                  ),
          ),
          if (best != null) ...[
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(Icons.timer_outlined, color: scheme.primary),
                title: Text(
                  'Latest best time: ${best.event.label} '
                  '${best.course.toUpperCase()}',
                ),
                subtitle: Text(
                  '${tidyMeetName(best.meetName)}  ·  ${formatDate(best.date)}',
                ),
                trailing: Text(
                  formatSwimTime(best.timeCs),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                onTap: onTimes,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
