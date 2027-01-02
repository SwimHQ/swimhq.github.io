import 'package:material_ui/material_ui.dart';

import '../club_extras.dart';
import '../season_rules.dart';
import '../open_club.dart';
import '../attendance_rules.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../streak.dart';
import 'common.dart';

/// Everything one summary card shows, loaded together.
class ChildSummary {
  ChildSummary({
    required this.nextTraining,
    required this.nextMeet,
    required this.seasonPercent,
    required this.week,
    this.schedule = const [],
    this.marks = const [],
    this.meets = const [],
    this.streak,
  });
  final ScheduleEntry? nextTraining;
  final ClubEvent? nextMeet;
  final int? seasonPercent;
  final String week; // like "3/6"

  /// Training from this Monday to 2 weeks from now, soonest first.
  final List<ScheduleEntry> schedule;

  /// This season's attendance marks.
  final List<AttendanceRecord> marks;

  /// The coming meets, soonest first.
  final List<ClubEvent> meets;

  /// Null outside a club's pages, and when the club turned streaks off.
  final Streak? streak;
}

/// Loads one child's next training, next meet, season attendance % and
/// this week's attendance, using the same reads as the child's full page.
///
/// [clubId] is for pages outside a club; inside one its rules are known.
Future<ChildSummary> loadChildSummary(Swimmer swimmer, {String? clubId}) async {
  final swimmerId = swimmer.id;
  // Read first: when the season starts decides which marks count.
  final AttendanceRules rules;
  final SeasonRules seasons;
  if (clubId == null) {
    await OpenClub.ready();
    (rules, seasons) = (AttendanceRules.shown, SeasonRules.shown);
  } else {
    (rules, seasons) = await (
      AttendanceRules.setting.load(clubId),
      SeasonRules.setting.load(clubId),
    ).wait;
  }
  final today = dateOnly();
  final monday = weekStart(today);
  final seasonStart = seasons.start(today);
  // The week can start before the season does.
  final marksFrom = monday.isBefore(seasonStart) ? monday : seasonStart;
  final results = await Future.wait([
    db.rpc(
      'swimmer_schedule',
      params: {
        'p_swimmer_id': swimmerId,
        'p_from': dbDate(monday),
        'p_to': dbDate(today.add(const Duration(days: 14))),
      },
    ),
    db.rpc(
      'swimmer_attendance',
      params: {
        'p_swimmer_id': swimmerId,
        // Further back than the season: a streak carries on into a new one.
        'p_from': dbDate(streakFrom(today)),
        'p_to': dbDate(today),
      },
    ),
    db.rpc(
      'swimmer_events',
      params: {
        'p_swimmer_id': swimmerId,
        'p_from': dbDate(today),
        'p_to': dbDate(today.add(const Duration(days: 183))),
      },
    ),
  ]);
  final schedule = [
    for (final r in results[0] as List) ScheduleEntry.fromRow(r),
  ]..sort(byDayThenStart((e) => e.date.millisecondsSinceEpoch, (e) => e.start));
  final yearMarks = [
    for (final r in results[1] as List) AttendanceRecord.fromRow(r),
  ];
  final marks = [
    for (final m in yearMarks)
      if (!m.date.isBefore(marksFrom)) m,
  ];
  final meets =
      [for (final r in results[2] as List) ClubEvent.fromRow(r)]
          .where((e) => e.kind == 'meet' && e.isFor(swimmer.gender))
          .toList()
        ..sort(
          byDayThenStart(
            (e) => e.startDate.millisecondsSinceEpoch,
            (e) => e.start,
          ),
        );
  final sunday = monday.add(const Duration(days: 6));
  bool inWeek(DateTime d) => !d.isBefore(monday) && !d.isAfter(sunday);
  return ChildSummary(
    nextTraining: nextSession(schedule),
    nextMeet: meets.isEmpty ? null : meets.first,
    seasonPercent: AttendanceSummary.of(
      marks.where((m) => !m.date.isBefore(seasonStart)),
      rules,
    ).percent,
    week: weekAttendance(
      schedule.where((e) => inWeek(e.date)).toList(),
      marks.where((m) => inWeek(m.date)).toList(),
      rules,
    ),
    schedule: schedule,
    marks: marks,
    meets: meets,
    streak: clubId == null && ClubExtras.shown.streaks
        ? attendanceStreak(yearMarks)
        : null,
  );
}

/// "Tue 22 Dec  ·  4:30-7:00 PM  ·  PM".
String nextTrainingText(ScheduleEntry? t) => t == null
    ? 'None in the next 2 weeks'
    : [
        formatDayShort(t.date),
        timeRange(t.start!, t.end!),
        if (t.label != null) t.label!,
      ].join('  ·  ');

/// "PSI Grand Prix  ·  Sun 3 - Tue 5 Jan".
String nextMeetText(ClubEvent? m) =>
    m == null ? 'No meet coming up' : '${m.title}  ·  ${eventWhen(m)}';

/// A parent's one-card summary of a child: name, birthday, next training,
/// next meet, and attendance (season % and this week, like "3/6").
/// Tapping it opens the child's full page.
class ChildSummaryCard extends StatefulWidget {
  const ChildSummaryCard({
    super.key,
    required this.swimmer,
    this.clubId,
    this.onTap,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 0),
  });
  final Swimmer swimmer;

  /// Their club, on a page outside it.
  final String? clubId;

  /// Null: the card can't be tapped (a parent who hasn't confirmed their
  /// email yet).
  final VoidCallback? onTap;
  final EdgeInsetsGeometry margin;

  @override
  State<ChildSummaryCard> createState() => _ChildSummaryCardState();
}

class _ChildSummaryCardState extends State<ChildSummaryCard>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _summary = _load();

  late Future<ChildSummary> _summary = _load();

  Future<ChildSummary> _load() =>
      loadChildSummary(widget.swimmer, clubId: widget.clubId);

  @override
  Widget build(BuildContext context) {
    final s = widget.swimmer;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: widget.margin,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.displayName, style: text.titleLarge),
                        Text(
                          'Born ${formatDate(s.birthDate)}  ·  '
                          'Age ${ageOn(s.birthDate)}',
                          style: text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (widget.onTap != null) const Icon(Icons.chevron_right),
                ],
              ),
              if (!s.active)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${s.firstName} has left this club.'),
                )
              else
                FutureBuilder<ChildSummary>(
                  future: _summary,
                  builder: (context, snapshot) {
                    final d = snapshot.data;
                    if (d == null) {
                      return LoadState(
                        error: snapshot.error,
                        onRetry: () => setState(() => _summary = _load()),
                      );
                    }
                    final t = d.nextTraining;
                    final m = d.nextMeet;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        SummaryLine(
                          icon: Icons.pool,
                          label: 'Next training',
                          value: nextTrainingText(t),
                        ),
                        SummaryLine(
                          icon: Icons.emoji_events,
                          label: 'Next meet',
                          value: nextMeetText(m),
                        ),
                        const SizedBox(height: 8),
                        StatRow(
                          left: StatTile(
                            value: d.seasonPercent == null
                                ? '–'
                                : '${d.seasonPercent}%',
                            label: 'Attendance this season',
                          ),
                          right: StatTile(value: d.week, label: 'This week'),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An icon, a bold label and its value: "Next meet: PSI Grand Prix".
class SummaryLine extends StatelessWidget {
  const SummaryLine({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Two number tiles side by side, the same height.
class StatRow extends StatelessWidget {
  const StatRow({super.key, required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Expanded(child: right),
      ],
    ),
  );
}

/// A big number with a small label, on a light blue tile.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.onTap,
  });
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: text.headlineSmall?.copyWith(color: scheme.primary),
              ),
              Text(label, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
