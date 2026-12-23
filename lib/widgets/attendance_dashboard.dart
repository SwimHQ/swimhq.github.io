import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/athlete_attendance_screen.dart';
import 'common.dart';
import 'place_badge.dart';
import 'swimmer_attendance.dart';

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
  late Future<List<AttendanceCountRow>> _data = _load();

  /// "All who trained" (false) or "On time only" (true, for awards).
  bool _onTimeOnly = false;

  /// Groups combined into one result. Empty = the whole club.
  final Set<String> _groups = {};

  /// What the Late / Early-Up box counts: 'both', 'late' or 'early_up'.
  String _lateFilter = 'both';

  Future<List<AttendanceCountRow>> _load() async {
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
    return [for (final r in rows as List) AttendanceCountRow.fromRow(r)];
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
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('All who trained')),
                  ButtonSegment(value: true, label: Text('On time only')),
                ],
                selected: {_onTimeOnly},
                // Same numbers from the database, counted another way:
                // no need to load again.
                onSelectionChanged: (s) =>
                    setState(() => _onTimeOnly = s.first),
              ),
            ),
            FutureBuilder<List<AttendanceCountRow>>(
              future: _data,
              builder: (context, snapshot) {
                final rows = snapshot.data;
                if (rows == null ||
                    snapshot.connectionState == ConnectionState.waiting) {
                  return LoadState(error: snapshot.error, onRetry: _reload);
                }
                // Every group with marks in this period, for the picker.
                final allGroups = AttendanceDashboardData(rows).groups;
                final picked = {
                  for (final g in allGroups)
                    if (_groups.contains(g.id)) g.id,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (allGroups.length > 1) _groupPicker(allGroups, picked),
                    _body(
                      context,
                      AttendanceDashboardData(
                        rows,
                        onTimeOnly: _onTimeOnly,
                        groupIds: picked,
                      ),
                      picked.isEmpty
                          ? 'whole club'
                          : [
                              for (final g in allGroups)
                                if (picked.contains(g.id)) g.name,
                            ].join(' + '),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Chips to pick groups to combine: "Whole club" or any mix of groups.
  Widget _groupPicker(List<AttendanceRate> groups, Set<String> picked) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Combine groups (tap to pick one or more)',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                label: const Text('Whole club'),
                selected: picked.isEmpty,
                onSelected: (_) => setState(_groups.clear),
              ),
              for (final g in groups)
                FilterChip(
                  label: Text(g.name),
                  selected: picked.contains(g.id),
                  onSelected: (on) => setState(() {
                    // Forget groups not shown in this period.
                    _groups.retainAll(picked);
                    on ? _groups.add(g.id) : _groups.remove(g.id);
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// [who] is "whole club" or the combined groups, e.g. "Seniors + Juniors 2".
  Widget _body(BuildContext context, AttendanceDashboardData data, String who) {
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
    final lateEarly = data.lateOrEarlyUp(_lateFilter);
    final lateLabel = lateFilterLabels[_lateFilter]!;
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
                  '$who, $_when\n'
                  '${_marks(club)}',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _MarkCounts(summary: club, lateFilter: _lateFilter),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Show:', style: text.bodySmall),
              for (final f in lateFilterLabels.entries)
                ChoiceChip(
                  label: Text(
                    f.key == 'both' ? 'Late + Early-Up' : '${f.value} only',
                  ),
                  selected: _lateFilter == f.key,
                  onSelected: (_) => setState(() => _lateFilter = f.key),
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
        if (lateEarly.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextButton.icon(
              icon: const Icon(Icons.filter_list),
              label: Text('See who was $lateLabel'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _LateEarlyUpPage(
                    data: data,
                    when: _when,
                    initialFilter: _lateFilter,
                    // Most times late first: a count, not a prize, so no medals.
                    tile: (s, i) => _swimmerTile(s, scheme, i),
                  ),
                ),
              ),
            ),
          ),
        if (data.swimmers.isNotEmpty)
          SeeAllButton(
            count: data.swimmers.length,
            title: 'Attendance, $_when',
            page: Column(
              children: [
                // Highest first, like the list above.
                for (final (i, s) in data.highestFirst.indexed)
                  _swimmerTile(s, scheme, i + 1, medals: true),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            '${_onTimeOnly ? 'On time only: only Present and Competition '
                      'count. Late, Early-Up and Did not finish count as '
                      'missed (use this for end-of-year awards).' : 'All who '
                      'trained: Competition counts as present. Late, '
                      'Early-Up and Did not finish count as present but '
                      'only as half.'} Excused '
            'sessions are not counted. $extraSessionRule Below $lowAttendancePercent% is '
            'shown in red. Late / Early-Up also counts Did not finish '
            '(pick Late only or Early-Up only to count just that). '
            'Tap See all for each swimmer.',
            style: text.bodySmall,
          ),
        ),
      ],
    );
  }

  /// [rank] is the swimmer's place in the list (1, 2, 3...), shown in the
  /// circle so it isn't mistaken for their group's level.
  Widget _swimmerTile(
    AttendanceRate s,
    ColorScheme scheme,
    int rank, {
    bool medals = false,
  }) => _RateTile(
    rate: s,
    rank: rank,
    medals: medals,
    subtitle:
        '${[if (s.groupName != null) s.groupName!, marksBreakdown(s.summary)].join('  ·  ')}\n'
        '${trainedLine(s.summary)}',
    colour: _colour(s.summary.percent, scheme),
    onTap: () => _openSwimmer(s),
  );

  /// "Present 20 · Late 3 · Early-Up 1 · Absent 2"
  /// "Trained 24 of 26 · Late / Early-Up count as half".
  static String _marks(AttendanceSummary s) =>
      '${marksBreakdown(s)}\n${trainedLine(s)}';

  static Color? _colour(int? percent, ColorScheme scheme) {
    if (percent == null) return null;
    return percent < lowAttendancePercent
        ? scheme.error
        : BrandPalette.forBrightness(scheme.brightness).success;
  }
}

/// The Late / Early-Up filter's choices and how they read.
const lateFilterLabels = {
  'both': 'Late / Early-Up',
  'late': 'Late',
  'early_up': 'Early-Up',
};

/// Four numbers for the period: Present (with Competition), Late /
/// Early-Up (with Did not finish), Absent and Excused. With [lateFilter]
/// 'late' or 'early_up' the second box counts only that mark.
class _MarkCounts extends StatelessWidget {
  const _MarkCounts({required this.summary, this.lateFilter = 'both'});
  final AttendanceSummary summary;
  final String lateFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = summary.count;
    final boxes = [
      (
        'Present',
        c('present') + c('competition'),
        BrandPalette.of(context).success,
      ),
      (
        lateFilterLabels[lateFilter]!,
        switch (lateFilter) {
          'late' => c('late'),
          'early_up' => c('early_up'),
          _ => c('late') + c('early_up') + c('dnf'),
        },
        null,
      ),
      ('Absent', c('absent'), theme.colorScheme.error),
      ('Excused', c('excused'), null),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          for (final (label, n, colour) in boxes)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      '$n',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colour,
                      ),
                    ),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One row: badge, name, a bar and the percentage.
class _RateTile extends StatelessWidget {
  const _RateTile({
    required this.rate,
    required this.subtitle,
    this.rank,
    this.medals = false,
    this.colour,
    this.onTap,
  });
  final AttendanceRate rate;
  final String subtitle;
  final int? rank; // swimmers: place in the list; groups: null (level badge)

  /// Gold, silver and bronze for the top three.
  final bool medals;
  final Color? colour;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = rate.summary.percent;
    final plain = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListTile(
      dense: true,
      leading: rank == null
          ? LevelBadge(level: rate.level, colour: rate.colour)
          : medals
          ? PlaceBadge(rank!, radius: 16, otherColour: plain)
          : CircleAvatar(
              radius: 16,
              backgroundColor: plain,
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

/// Swimmers who were Late and/or Early-Up in the period, with a filter.
class _LateEarlyUpPage extends StatefulWidget {
  const _LateEarlyUpPage({
    required this.data,
    required this.when,
    required this.tile,
    this.initialFilter = 'both',
  });
  final AttendanceDashboardData data;
  final String initialFilter;
  final String when;
  final Widget Function(AttendanceRate swimmer, int place) tile;

  @override
  State<_LateEarlyUpPage> createState() => _LateEarlyUpPageState();
}

class _LateEarlyUpPageState extends State<_LateEarlyUpPage> {
  late String _which = widget.initialFilter;

  static const _filters = {
    'both': 'Late or Early-Up',
    'late': 'Late',
    'early_up': 'Early-Up',
  };

  @override
  Widget build(BuildContext context) {
    final list = widget.data.lateOrEarlyUp(_which);
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text('Late / Early-Up, ${widget.when}'),
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _filters.entries)
                  ChoiceChip(
                    label: Text(f.value),
                    selected: _which == f.key,
                    onSelected: (_) => setState(() => _which = f.key),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              list.isEmpty
                  ? 'Nobody.'
                  : '${list.length} '
                        '${list.length == 1 ? 'swimmer' : 'swimmers'}, '
                        'most times first. They still count as present, '
                        'but only as half.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final (i, s) in list.indexed) widget.tile(s, i + 1),
        ],
      ),
    );
  }
}
