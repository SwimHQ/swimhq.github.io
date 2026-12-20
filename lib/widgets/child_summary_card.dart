import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'common.dart';

/// Everything one summary card shows, loaded together.
class ChildSummary {
  ChildSummary({
    required this.nextTraining,
    required this.nextMeet,
    required this.seasonPercent,
    required this.week,
  });
  final ScheduleEntry? nextTraining;
  final ClubEvent? nextMeet;
  final int? seasonPercent;
  final String week; // like "3/6"
}

/// Loads one child's next training, next meet, season attendance % and
/// this week's attendance, using the same reads as the child's full page.
Future<ChildSummary> loadChildSummary(String swimmerId) async {
  final today = dateOnly();
  final monday = weekStart(today);
  final seasonStart = DateTime(today.year, 1, 1);
  // In early January the week can start last year.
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
        'p_from': dbDate(marksFrom),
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
  final marks = [
    for (final r in results[1] as List) AttendanceRecord.fromRow(r),
  ];
  final meets =
      [for (final r in results[2] as List) ClubEvent.fromRow(r)]
          .where((e) => e.kind == 'meet')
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
    seasonPercent: AttendanceSummary(
      marks.where((m) => !m.date.isBefore(seasonStart)).map((m) => m.status),
    ).percent,
    week: weekAttendance(
      schedule.where((e) => inWeek(e.date)).toList(),
      marks.where((m) => inWeek(m.date)).toList(),
    ),
  );
}

/// A parent's one-card summary of a child: name, birthday, next training,
/// next meet, and attendance (season % and this week, like "3/6").
/// Tapping it opens the child's full page.
class ChildSummaryCard extends StatefulWidget {
  const ChildSummaryCard({
    super.key,
    required this.swimmer,
    this.onTap,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 0),
  });
  final Swimmer swimmer;

  /// Null: the card can't be tapped (a parent who hasn't confirmed their
  /// email yet).
  final VoidCallback? onTap;
  final EdgeInsetsGeometry margin;

  @override
  State<ChildSummaryCard> createState() => _ChildSummaryCardState();
}

class _ChildSummaryCardState extends State<ChildSummaryCard> {
  late Future<ChildSummary> _summary = loadChildSummary(widget.swimmer.id);

  @override
  Widget build(BuildContext context) {
    final s = widget.swimmer;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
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
                        Text(s.fullName, style: text.titleLarge),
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
                        onRetry: () =>
                            setState(() => _summary = loadChildSummary(s.id)),
                      );
                    }
                    final t = d.nextTraining;
                    final m = d.nextMeet;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        _line(
                          Icons.pool,
                          'Next training',
                          t == null
                              ? 'None in the next 2 weeks'
                              : [
                                  formatDayShort(t.date),
                                  timeRange(t.start!, t.end!),
                                  if (t.label != null) t.label!,
                                ].join('  ·  '),
                          scheme,
                        ),
                        _line(
                          Icons.emoji_events,
                          'Next meet',
                          m == null
                              ? 'No meet coming up'
                              : '${m.title}  ·  ${eventWhen(m)}',
                          scheme,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _stat(
                              context,
                              d.seasonPercent == null
                                  ? '–'
                                  : '${d.seasonPercent}%',
                              'Attendance this season',
                            ),
                            const SizedBox(width: 12),
                            _stat(context, d.week, 'This week'),
                          ],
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

  Widget _line(IconData icon, String label, String value, ColorScheme scheme) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(width: 8),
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

  Widget _stat(BuildContext context, String value, String label) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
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
    );
  }
}
