import 'package:material_ui/material_ui.dart';

import '../season_rules.dart';
import '../open_club.dart';
import '../attendance_rules.dart';
import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import 'brand_parts.dart';
import 'common.dart';

/// How the attendance percentage is worked out, in words.
String attendanceRule() =>
    'Competition counts as present. '
    '${AttendanceRules.shown.partSentence} Excused sessions are not counted. $extraSessionRule';

/// How extra (optional) sessions count, in words.
const extraSessionRule =
    'Extra sessions are optional: coming adds half a session, and missing '
    'one is not counted.';

/// One swimmer's marks this season so far.
Future<List<AttendanceRecord>> loadSeasonAttendance(String swimmerId) async {
  await OpenClub.ready();
  final today = dateOnly();
  final rows = await db.rpc(
    'swimmer_attendance',
    params: {
      'p_swimmer_id': swimmerId,
      'p_from': dbDate(SeasonRules.shown.start(today)),
      'p_to': dbDate(today),
    },
  );
  return [for (final r in rows as List) AttendanceRecord.fromRow(r)];
}

/// The season in one look, for families: the percentage against the goal,
/// and what each kind of mark counts as.
class _FamilySummary extends StatelessWidget {
  const _FamilySummary({required this.summary, required this.marked});
  final AttendanceSummary summary;
  final int marked;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final soft = text.bodyMedium!.copyWith(color: c.secondaryText);
    final percent = summary.percent;
    final meets = summary.count('competition');
    const halves = ['late', 'early_up', 'dnf'];
    final half = halves.fold(0, (sum, s) => sum + summary.count(s));
    // Which ones they were: "2 Late, 1 Did not finish".
    final which = [
      for (final s in halves)
        if (summary.count(s) > 0) '${summary.count(s)} ${attendanceLabel(s)}',
    ].join(', ');
    Widget tile(String label, String note, int n, Color colour) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? c.surfaceMuted
            : c.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.titleSmall),
                Text(note, style: soft),
              ],
            ),
          ),
          Text(
            '$n',
            style: text.headlineSmall!.copyWith(color: n == 0 ? null : colour),
          ),
        ],
      ),
    );
    Widget pair(Widget a, Widget b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: a),
          const SizedBox(width: 8),
          Expanded(child: b),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                percent == null ? '–' : '$percent%',
                style: text.displayMedium!.copyWith(
                  color: (percent ?? 0) >= lowAttendancePercent
                      ? c.success
                      : c.text,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'This season, goal $lowAttendancePercent%\n'
                  '$marked sessions marked',
                  textAlign: TextAlign.end,
                  style: soft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          GoalBar(percent: percent ?? 0, goal: lowAttendancePercent),
          const SizedBox(height: 10),
          pair(
            tile(
              'Present',
              meets == 0 ? 'count in full' : '$meets at meets',
              summary.count('present') + meets,
              c.success,
            ),
            tile(
              switch (summary.rules.partCounts) {
                'count in part' => 'Late, Early-Up',
                final counts => 'C${counts.substring(1)}',
              },
              which.isEmpty ? 'late, early-up' : which,
              half,
              c.warning,
            ),
          ),
          const SizedBox(height: 8),
          pair(
            tile('Absent', 'count as zero', summary.count('absent'), c.danger),
            tile('Excused', 'not counted', summary.count('excused'), c.text),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// One swimmer's attendance this season so far: the percentage,
/// the count of each mark, and the most recent sessions. Families see
/// this for themselves or their children. Coaches also see their notes, and
/// parents the notes about their child.
class SwimmerAttendance extends StatefulWidget {
  const SwimmerAttendance({
    super.key,
    required this.swimmerId,
    this.showGroup = false,
    this.recentDays,
    this.showAll = false,
  });
  final String swimmerId;

  /// List only the sessions from the last this many calendar days
  /// (today counts as one) before "Show all", with the summary drawn for
  /// families. Null: the latest 10, as coaches see it.
  final int? recentDays;

  /// Starts with the whole season listed.
  final bool showAll;

  /// Coaches see which group each session was in. Families don't, so
  /// they can't read a swimmer's past group moves from the list.
  final bool showGroup;

  @override
  State<SwimmerAttendance> createState() => _SwimmerAttendanceState();
}

class _SwimmerAttendanceState extends State<SwimmerAttendance>
    with NewSeasonReload {
  @override
  void loadNewSeason() {
    _records = _load();
    _showAll = widget.showAll;
  }

  late Future<List<AttendanceRecord>> _records = _load();
  late bool _showAll = widget.showAll;

  Future<List<AttendanceRecord>> _load() =>
      loadSeasonAttendance(widget.swimmerId);

  @override
  void didUpdateWidget(SwimmerAttendance old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId) {
      _records = _load();
      _showAll = widget.showAll;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AttendanceRecord>>(
      future: _records,
      builder: (context, snapshot) {
        final records = snapshot.data;
        if (records == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() => _records = _load()),
          );
        }
        if (records.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text('No attendance taken yet this season.'),
          );
        }
        final text = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        final summary = AttendanceSummary.of(records);
        final days = widget.recentDays;
        final since = dateOnly().subtract(Duration(days: (days ?? 1) - 1));
        final shown = _showAll
            ? records
            : days == null
            ? records.take(10).toList()
            : records.where((r) => !r.date.isBefore(since)).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (days != null)
              _FamilySummary(summary: summary, marked: records.length)
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      summary.percent == null ? '–' : '${summary.percent}%',
                      style: text.displaySmall?.copyWith(color: scheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'this season (${SeasonRules.shown.since})\n'
                        '${records.length} sessions marked',
                        style: text.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final st in attendanceStatuses)
                      if (summary.count(st) > 0)
                        Chip(
                          label: Text(
                            '${attendanceLabel(st)} ${summary.count(st)}',
                          ),
                        ),
                  ],
                ),
              ),
            ],
            // Families get this behind a "How it counts" link instead.
            if (widget.showGroup)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(attendanceRule()),
              ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('No sessions in the last $days days.'),
              ),
            for (final r in shown)
              ListTile(
                // Larger words for families.
                dense: days == null,
                visualDensity: days == null
                    ? null
                    : const VisualDensity(vertical: -3),
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: _colour(r.status, scheme),
                  foregroundColor: scheme.surface,
                  child: Text(attendanceLetter(r.status)),
                ),
                title: Text(
                  '${formatDayShort(r.date)}   ${timeRange(r.start, r.end)}',
                ),
                subtitle: Text(
                  [
                    r.status == 'excused' && r.excuseReason != null
                        ? 'Excused (${excuseLabel(r.excuseReason!)})'
                        : attendanceLabel(r.status),
                    if (r.isExtra) 'Extra session',
                    if (widget.showGroup && r.groupName.isNotEmpty) r.groupName,
                    if (r.note != null) 'Note: ${r.note}',
                  ].join('  ·  '),
                ),
              ),
            if (records.length > shown.length)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextButton(
                  onPressed: () => setState(() => _showAll = true),
                  child: Text('Show all ${records.length}'),
                ),
              ),
          ],
        );
      },
    );
  }

  Color _colour(String status, ColorScheme scheme) => switch (status) {
    'present' ||
    'competition' => BrandPalette.forBrightness(scheme.brightness).success,
    'absent' => scheme.error,
    'excused' => BrandPalette.forBrightness(scheme.brightness).secondaryText,
    _ => BrandPalette.forBrightness(scheme.brightness).warning,
  };
}
