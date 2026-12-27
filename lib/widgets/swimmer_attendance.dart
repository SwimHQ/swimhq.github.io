import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import 'common.dart';

/// How the attendance percentage is worked out, in words.
const attendanceRule =
    'Competition counts as present. Late, Early-Up and Did not finish count '
    'as half. Excused sessions are not counted. $extraSessionRule';

/// How extra (optional) sessions count, in words.
const extraSessionRule =
    'Extra sessions are optional: coming adds half a session, and missing '
    'one is not counted.';

/// One swimmer's attendance this season (1 Jan to today): the percentage,
/// the count of each mark, and the most recent sessions. Families see
/// this for themselves or their children; coaches also see their notes.
class SwimmerAttendance extends StatefulWidget {
  const SwimmerAttendance({
    super.key,
    required this.swimmerId,
    this.showGroup = false,
    this.recentDays,
  });
  final String swimmerId;

  /// List only the sessions from the last this many calendar days
  /// (today counts as one) before "Show all". Null: the latest 10.
  final int? recentDays;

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
    _showAll = false;
  }

  late Future<List<AttendanceRecord>> _records = _load();
  bool _showAll = false;

  Future<List<AttendanceRecord>> _load() async {
    final today = dateOnly();
    final rows = await db.rpc(
      'swimmer_attendance',
      params: {
        'p_swimmer_id': widget.swimmerId,
        'p_from': dbDate(DateTime(today.year, 1, 1)),
        'p_to': dbDate(today),
      },
    );
    return [for (final r in rows as List) AttendanceRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(SwimmerAttendance old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId) {
      _records = _load();
      _showAll = false;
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
                      'this season (since 1 Jan)\n'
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
            // Families get this behind a "How it counts" link instead.
            if (widget.showGroup)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(attendanceRule),
              ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('No sessions in the last $days days.'),
              ),
            for (final r in shown)
              ListTile(
                dense: true,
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
