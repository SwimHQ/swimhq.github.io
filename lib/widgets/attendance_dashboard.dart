import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/athlete_attendance_screen.dart';
import 'common.dart';

/// The coach's attendance summary at the top of the Today tab: the club's
/// attendance rate for this week, any month (arrows to go back) or this
/// season, each group's rate, and
/// the 3 swimmers with the highest and the 3 with the lowest attendance.
class AttendanceDashboard extends StatefulWidget {
  const AttendanceDashboard({
    super.key,
    required this.club,
    this.refreshCount = 0,
  });
  final Membership club;

  /// Bump this to load the numbers again (e.g. after attendance is saved).
  final int refreshCount;

  @override
  State<AttendanceDashboard> createState() => _AttendanceDashboardState();
}

class _AttendanceDashboardState extends State<AttendanceDashboard> {
  String _period = 'month';

  /// Which month the Month view shows: 0 = this month, 1 = last month...
  int _monthsBack = 0;
  late Future<AttendanceDashboardData> _data = _load();

  Future<AttendanceDashboardData> _load() async {
    final today = dateOnly();
    final (from, to) = _period == 'month'
        ? dashboardMonth(_monthsBack, today)
        : (dashboardPeriodStart(_period, today), today);
    final rows = await db.rpc(
      'club_attendance_summary',
      params: {
        'p_club_id': widget.club.clubId,
        'p_from': dbDate(from),
        'p_to': dbDate(to),
      },
    );
    return AttendanceDashboardData([
      for (final r in rows as List) AttendanceCountRow.fromRow(r),
    ]);
  }

  void _reload() => setState(() => _data = _load());

  /// Whether an earlier month is showing (not this month).
  bool get _pastMonth => _period == 'month' && _monthsBack > 0;

  /// "this week", "this month", "this season" or "October 2026".
  String get _when => _pastMonth
      ? monthLabel(dashboardMonth(_monthsBack).$1)
      : dashboardPeriodLabel(_period).toLowerCase();

  void _changeMonth(int by) {
    _monthsBack += by;
    _reload();
  }

  @override
  void didUpdateWidget(AttendanceDashboard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount ||
        old.club.clubId != widget.club.clubId) {
      _data = _load();
    }
  }

  void _openSwimmer(AttendanceRate s) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AthleteAttendanceScreen(
          club: widget.club,
          swimmerId: s.id,
          name: s.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('Attendance summary', style: text.titleMedium),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final p in dashboardPeriods)
                    ButtonSegment(
                      value: p,
                      label: Text(dashboardPeriodLabel(p).split(' ').last),
                    ),
                ],
                selected: {_period},
                onSelectionChanged: (s) {
                  _period = s.first;
                  _reload();
                },
              ),
            ),
            if (_period == 'month')
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Earlier month',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _changeMonth(1),
                    ),
                    Expanded(
                      child: Text(
                        monthLabel(dashboardMonth(_monthsBack).$1),
                        textAlign: TextAlign.center,
                        style: text.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Later month',
                      icon: const Icon(Icons.chevron_right),
                      // Can't go past this month.
                      onPressed: _monthsBack == 0
                          ? null
                          : () => _changeMonth(-1),
                    ),
                  ],
                ),
              ),
            FutureBuilder<AttendanceDashboardData>(
              future: _data,
              builder: (context, snapshot) {
                final data = snapshot.data;
                if (data == null ||
                    snapshot.connectionState == ConnectionState.waiting) {
                  return LoadState(error: snapshot.error, onRetry: _reload);
                }
                return _body(context, data);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AttendanceDashboardData data) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(
          _pastMonth
              ? 'No attendance taken in $_when.'
              : 'No attendance taken $_when yet.',
        ),
      );
    }
    final club = data.club;
    final highest = data.highest();
    final lowest = data.lowest();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                club.percent == null ? '–' : '${club.percent}%',
                style: text.displaySmall?.copyWith(
                  color: _colour(club.percent, scheme),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'whole club, $_when\n'
                  '${_marks(club)}',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('By group', style: text.titleSmall),
        ),
        for (final g in data.groups)
          _RateTile(
            rate: g,
            subtitle: _marks(g.summary),
            colour: _colour(g.summary.percent, scheme),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Highest attendance', style: text.titleSmall),
        ),
        if (highest.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Nobody yet.'),
          ),
        for (final (i, s) in highest.indexed) _swimmerTile(s, scheme, i + 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Lowest attendance', style: text.titleSmall),
        ),
        if (lowest.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Nobody yet.'),
          ),
        for (final (i, s) in lowest.indexed) _swimmerTile(s, scheme, i + 1),
        if (data.swimmers.length > highest.length + lowest.length)
          SeeAllButton(
            count: data.swimmers.length,
            title: 'Attendance, $_when',
            page: Column(
              children: [
                // Highest first, like the list above.
                for (final (i, s) in data.highestFirst.indexed)
                  _swimmerTile(s, scheme, i + 1),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'Competition counts as present. Late, Early-Up and Did not '
            'finish count as half. Excused '
            'sessions are not counted. Below $lowAttendancePercent% is '
            'shown in red.',
            style: text.bodySmall,
          ),
        ),
      ],
    );
  }

  /// [rank] is the swimmer's place in the list (1, 2, 3...), shown in the
  /// circle so it isn't mistaken for their group's level.
  Widget _swimmerTile(AttendanceRate s, ColorScheme scheme, int rank) =>
      _RateTile(
        rate: s,
        rank: rank,
        subtitle: [
          if (s.groupName != null) s.groupName!,
          _marks(s.summary),
        ].join('  ·  '),
        colour: _colour(s.summary.percent, scheme),
        onTap: () => _openSwimmer(s),
      );

  /// "12 sessions: 9 present, 2 late, 1 absent".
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
    return percent < lowAttendancePercent ? scheme.error : BrandColors.success;
  }
}

/// One row: badge, name, a bar and the percentage.
class _RateTile extends StatelessWidget {
  const _RateTile({
    required this.rate,
    required this.subtitle,
    this.rank,
    this.colour,
    this.onTap,
  });
  final AttendanceRate rate;
  final String subtitle;
  final int? rank; // swimmers: place in the list; groups: null (level badge)
  final Color? colour;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = rate.summary.percent;
    return ListTile(
      dense: true,
      leading: rank == null
          ? LevelBadge(level: rate.level, colour: rate.colour)
          : CircleAvatar(
              radius: 16,
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest,
              child: Text('$rank'),
            ),
      title: Text(rate.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: percent == null ? 0 : percent / 100,
            color: colour,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
          const SizedBox(height: 4),
          Text(subtitle),
        ],
      ),
      trailing: Text(
        percent == null ? '–' : '$percent%',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colour),
      ),
      onTap: onTap,
    );
  }
}
