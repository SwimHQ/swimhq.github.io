import 'package:material_ui/material_ui.dart';

import '../season_rules.dart';
import '../open_club.dart';
import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../widgets/attendance_chart.dart';
import '../widgets/common.dart';
import '../widgets/swimmer_attendance.dart';
import 'swimmer_screen.dart';

/// One swimmer's attendance this season as a graph, by week or by month,
/// with each week's or month's numbers listed under it. Opened by tapping
/// a swimmer on the coach's attendance summary.
class AthleteAttendanceScreen extends StatefulWidget {
  const AthleteAttendanceScreen({
    super.key,
    required this.club,
    required this.swimmerId,
    required this.name,
  });
  final Membership club;
  final String swimmerId;
  final String name;

  @override
  State<AthleteAttendanceScreen> createState() =>
      _AthleteAttendanceScreenState();
}

class _AthleteAttendanceScreenState extends State<AthleteAttendanceScreen>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _records = _load();

  String _period = 'week';
  late Future<List<AttendanceRecord>> _records = _load();

  Future<List<AttendanceRecord>> _load() async {
    await OpenClub.ready();
    final today = dateOnly();
    final rows = await db.rpc(
      'swimmer_attendance',
      params: {
        'p_swimmer_id': widget.swimmerId,
        'p_from': dbDate(SeasonRules.shown.start(today)),
        'p_to': dbDate(today),
      },
    );
    return [for (final r in rows as List) AttendanceRecord.fromRow(r)];
  }

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SwimmerScreen(club: widget.club, swimmerId: widget.swimmerId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          // The profile is a page for coaches, with things to change.
          if (!widget.club.isViewer)
            TextButton.icon(
              onPressed: _openProfile,
              icon: const Icon(Icons.person_outline),
              label: const Text('Profile'),
            ),
          const TopBarEnd(),
        ],
      ),
      body: FutureBuilder<List<AttendanceRecord>>(
        future: _records,
        builder: (context, snapshot) {
          final records = snapshot.data;
          if (records == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _records = _load()),
            );
          }
          return _body(context, records);
        },
      ),
    );
  }

  Widget _body(BuildContext context, List<AttendanceRecord> records) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final season = AttendanceSummary.of(records);
    final periods = attendanceByPeriod(records, _period);
    final withMarks = [
      for (final p in periods.reversed)
        if (p.summary.counts.isNotEmpty) p,
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    season.percent == null ? '–' : '${season.percent}%',
                    style: text.displaySmall?.copyWith(
                      color: _colour(season.percent, scheme),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'this season (${SeasonRules.shown.since})\n'
                      '${records.length} '
                      '${records.length == 1 ? 'session' : 'sessions'} marked',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'week', label: Text('Week')),
                  ButtonSegment(value: 'month', label: Text('Month')),
                ],
                selected: {_period},
                onSelectionChanged: (s) => setState(() => _period = s.first),
              ),
            ),
            if (records.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No attendance taken yet this season.'),
              )
            else ...[
              AttendanceChart(periods: periods, period: _period),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  '${attendanceRule()} '
                  'Below $lowAttendancePercent% is shown in red. Gaps are '
                  '${_period == 'week' ? 'weeks' : 'months'} with no marks.',
                  style: text.bodySmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  _period == 'week' ? 'By week' : 'By month',
                  style: text.titleSmall,
                ),
              ),
              for (final p in withMarks)
                ListTile(
                  dense: true,
                  title: Text(p.longLabel(_period)),
                  subtitle: Text(_marks(p.summary)),
                  trailing: Text(
                    p.summary.percent == null ? '–' : '${p.summary.percent}%',
                    style: text.titleMedium?.copyWith(
                      color: _colour(p.summary.percent, scheme),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// "3 marks: 2 present, 1 late".
  static String _marks(AttendanceSummary s) {
    final total = s.counts.values.fold(0, (a, b) => a + b);
    final parts = [
      for (final st in attendanceStatuses)
        if (s.count(st) > 0)
          '${s.count(st)} ${attendanceLabel(st).toLowerCase()}',
    ];
    return '$total ${total == 1 ? 'mark' : 'marks'}: ${parts.join(', ')}';
  }

  static Color? _colour(int? percent, ColorScheme scheme) {
    if (percent == null) return null;
    return percent < lowAttendancePercent
        ? scheme.error
        : BrandPalette.forBrightness(scheme.brightness).success;
  }
}
