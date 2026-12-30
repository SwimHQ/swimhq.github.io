import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import '../open_club.dart';
import '../attendance_rules.dart';
import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../screens/athlete_attendance_screen.dart';
import '../screens/day_summary_screen.dart';
import 'brand_parts.dart';
import 'common.dart';
import 'place_badge.dart';
import 'playday_race.dart';
import 'swimmer_attendance.dart';

/// The whole club's attendance rate this month and the month before, the
/// same numbers as the first slide of [AttendanceDashboard]. Null when
/// nothing is marked, or the month before can't be read.
typedef MonthRates = ({int? now, int? before});

Future<MonthRates> loadMonthRates(String clubId) async {
  await OpenClub.ready();
  final today = dateOnly();
  Future<List<AttendanceCountRow>> rows(int monthsBack) async {
    final (from, to) = dashboardMonth(monthsBack, today);
    final rows = await db.rpc(
      'club_attendance_summary',
      params: {'p_club_id': clubId, 'p_from': dbDate(from), 'p_to': dbDate(to)},
    );
    return [for (final r in rows as List) AttendanceCountRow.fromRow(r)];
  }

  final (now, before, elsewhere) = await (
    rows(0),
    // Only to compare with.
    rows(1).then<List<AttendanceCountRow>?>((r) => r, onError: (_) => null),
    loadTrainingElsewhere(clubId),
  ).wait;
  int? rate(List<AttendanceCountRow>? rows) => rows == null
      ? null
      : AttendanceDashboardData(
          rows,
          leftOut: elsewhere ?? const {},
        ).club.percent;
  return (now: rate(now), before: rate(before));
}

/// "Up from 74% in November", or null with nothing to compare.
String? rateChange(int? now, int? before, String month) =>
    now == null || before == null
    ? null
    : now == before
    ? 'Same as in $month'
    : '${now > before ? 'Up' : 'Down'} from $before% in $month';

/// The coach's attendance summary on the Attendance page: the club's
/// attendance rate for this week, any month (arrows to go back) or this
/// season, one slide for the whole club and one for each group. "See all"
/// lists every swimmer; "Options" holds the other ways to count. A button
/// opens who trained on one day.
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

class _AttendanceDashboardState extends State<AttendanceDashboard>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _data = _load();

  String _period = 'month';

  /// Which month the Month view shows: 0 = this month, 1 = last month...
  int _monthsBack = 0;
  late Future<_Counts> _data = _load();

  /// "All who trained" (false) or "On time only" (true, for awards).
  bool _onTimeOnly = false;

  /// Groups combined into one result. Empty = the whole club.
  final Set<String> _groups = {};

  /// What the Late / Early-Up box counts: 'both', 'late' or 'early_up'.
  String _lateFilter = 'both';

  /// The slide on screen: a group's id, or null for the first slide.
  String? _slide;

  Future<_Counts> _load() async {
    await OpenClub.ready();
    final lastDay = _period == 'month'
        ? dashboardMonth(_monthsBack).$2
        : dateOnly();
    final (counts, elsewhere, breaks) = await (
      _loadRows(),
      loadTrainingElsewhere(widget.club.clubId),
      loadBreaks(widget.club.clubId),
    ).wait;
    return (
      rows: counts.rows,
      before: counts.before,
      // Can't be read before its SQL is run: then everyone counts.
      leftOut: elsewhere ?? const <String>{},
      unlisted: breaks?.inactiveBy(lastDay) ?? const <String>{},
    );
  }

  Future<({List<AttendanceCountRow> rows, List<AttendanceCountRow>? before})>
  _loadRows() async {
    final today = dateOnly();
    if (_period != 'month') {
      final from = dashboardPeriodStart(_period, today);
      return (rows: await _rows((from, today)), before: null);
    }
    final both = await Future.wait<List<AttendanceCountRow>?>([
      _rows(dashboardMonth(_monthsBack, today)),
      // Only to compare with: the card works without it.
      _rows(dashboardMonth(_monthsBack + 1, today))
          .then<List<AttendanceCountRow>?>((r) => r, onError: (_) => null),
    ]);
    return (rows: both[0]!, before: both[1]);
  }

  Future<List<AttendanceCountRow>> _rows((DateTime, DateTime) days) async {
    final rows = await db.rpc(
      'club_attendance_summary',
      params: {
        'p_club_id': widget.club.clubId,
        'p_from': dbDate(days.$1),
        'p_to': dbDate(days.$2),
      },
    );
    return [for (final r in rows as List) AttendanceCountRow.fromRow(r)];
  }

  void _reload() => setState(() {
    _data = _load();
  });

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
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: FutureBuilder<_Counts>(
          future: _data,
          builder: (context, snapshot) {
            final rows = snapshot.data?.rows;
            final loading =
                rows == null ||
                snapshot.connectionState == ConnectionState.waiting;
            // Every group with marks in this period, for the picker.
            final allGroups = loading
                ? const <AttendanceRate>[]
                : AttendanceDashboardData(
                    rows,
                    leftOut: snapshot.data!.leftOut,
                  ).groups;
            final picked = {
              for (final g in allGroups)
                if (_groups.contains(g.id)) g.id,
            };
            AttendanceDashboardData count(List<AttendanceCountRow> rows) =>
                AttendanceDashboardData(
                  rows,
                  onTimeOnly: _onTimeOnly,
                  groupIds: picked,
                  leftOut: snapshot.data!.leftOut,
                  unlisted: snapshot.data!.unlisted,
                );
            final before = snapshot.data?.before;
            final data = loading ? null : count(rows);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _titleRow(context, allGroups),
                    const SizedBox(height: 8),
                    _periodRow(context),
                    if (data == null)
                      LoadState(error: snapshot.error, onRetry: _reload)
                    else
                      _body(
                        context,
                        data,
                        before == null ? null : count(before),
                        picked.isEmpty
                            ? 'Whole club'
                            : [
                                for (final g in allGroups)
                                  if (picked.contains(g.id)) g.name,
                              ].join(' + '),
                        combined: picked.length > 1,
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data != null && !data.isEmpty) _links(data),
                    // The database shows names by day to coaches only.
                    if (!widget.club.isViewer)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 8),
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(tapHeight, tapHeight),
                          ),
                          icon: const Icon(Icons.how_to_reg, size: 20),
                          label: const Text('See who trained on a day'),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  DaySummaryScreen(club: widget.club),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _titleRow(BuildContext context, List<AttendanceRate> allGroups) {
    // A dot on Options when the numbers are not counted the usual way.
    final changed = _onTimeOnly || _groups.isNotEmpty || _lateFilter != 'both';
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Text(
              'Attendance summary',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(tapHeight, tapHeight),
          ),
          iconAlignment: IconAlignment.end,
          icon: Badge(
            isLabelVisible: changed,
            child: const Icon(Icons.tune, size: 20),
          ),
          label: const Text('Options'),
          onPressed: () => _openOptions(allGroups),
        ),
      ],
    );
  }

  /// Week, month or season, with arrows to earlier months: beside it when
  /// there is room, else on their own line.
  Widget _periodRow(BuildContext context) {
    final buttons = ButtonRow<String>(
      options: const [
        ('week', 'Week'),
        ('month', 'Month'),
        ('season', 'Season'),
      ],
      selected: _period,
      onSelected: (p) {
        _period = p;
        _reload();
      },
    );
    if (_period != 'month') {
      return LayoutBuilder(
        builder: (context, box) => Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: box.maxWidth < _oneLine ? box.maxWidth : 240,
            child: buttons,
          ),
        ),
      );
    }
    final month = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _arrow(Icons.chevron_left, 'Earlier month', () => _changeMonth(1)),
        Flexible(
          child: Text(
            monthLabel(dashboardMonth(_monthsBack).$1),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        _arrow(
          Icons.chevron_right,
          'Later month',
          // Can't go past this month.
          _monthsBack == 0 ? null : () => _changeMonth(-1),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < _oneLine
          ? Column(children: [buttons, month])
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SizedBox(width: 240, child: buttons),
                SizedBox(width: 230, child: month),
              ],
            ),
    );
  }

  /// How wide the card's inside must be for the buttons and the month to
  /// sit next to each other.
  static const _oneLine = 480.0;

  Widget _arrow(IconData icon, String tooltip, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(
          minWidth: tapHeight,
          minHeight: tapHeight,
        ),
        icon: Icon(icon),
        onPressed: onPressed,
      );

  /// Every swimmer, and the ones who were late or left early.
  Widget _links(AttendanceDashboardData data) {
    final scheme = Theme.of(context).colorScheme;
    void open(WidgetBuilder page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: page));
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 4,
      children: [
        if (data.swimmers.isNotEmpty)
          CardLink(
            label: 'See all (${data.swimmers.length})',
            onPressed: () => open(
              (_) => Scaffold(
                appBar: AppBar(
                  actions: const [TopBarEnd()],
                  title: Text('Attendance, $_when'),
                ),
                body: ListView(
                  children: [
                    // Highest first.
                    for (final (i, s) in data.highestFirst.indexed)
                      _swimmerTile(s, scheme, i + 1),
                  ],
                ),
              ),
            ),
          ),
        if (data.lateOrEarlyUp(_lateFilter).isNotEmpty)
          CardLink(
            label: lateFilterLabels[_lateFilter]!,
            onPressed: () => open(
              (_) => _LateEarlyUpPage(
                data: data,
                when: _when,
                initialFilter: _lateFilter,
                // Most times late first: a count, not a prize, so no medals.
                tile: (s, i) => _swimmerTile(s, scheme, i, medals: false),
              ),
            ),
          ),
      ],
    );
  }

  /// The other ways to count, in a sheet so the card stays short.
  void _openOptions(List<AttendanceRate> allGroups) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final text = Theme.of(context).textTheme;
          // Same numbers from the database, counted another way: no need
          // to load again.
          void change(VoidCallback how) {
            setState(how);
            setSheet(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Attendance options', style: text.titleMedium),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('All who trained'),
                      ),
                      ButtonSegment(value: true, label: Text('On time only')),
                    ],
                    selected: {_onTimeOnly},
                    onSelectionChanged: (s) =>
                        change(() => _onTimeOnly = s.first),
                  ),
                  if (allGroups.length > 1) ...[
                    const SizedBox(height: 16),
                    _groupPicker(allGroups, change),
                  ],
                  const SizedBox(height: 16),
                  Text('Late / Early-Up box counts', style: text.bodySmall),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in lateFilterLabels.entries)
                        ChoiceChip(
                          label: Text(
                            f.key == 'both'
                                ? 'Late + Early-Up'
                                : '${f.value} only',
                          ),
                          selected: _lateFilter == f.key,
                          onSelected: (_) => change(() => _lateFilter = f.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(_howItCounts, style: text.bodySmall),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String get _howItCounts =>
      '${_onTimeOnly ? 'On time only: only Present and Competition '
                'count. Late, Early-Up and Did not finish count as '
                'missed (use this for end-of-year awards).' : 'All who '
                'trained: Competition counts as present. '
                '${AttendanceRules.shown.partSentence}'} Excused '
      'sessions are not counted. $extraSessionRule Below $lowAttendancePercent% is '
      'shown in red. Late / Early-Up also counts Did not finish '
      '(pick Late only or Early-Up only to count just that). '
      'Swimmers marked as training with another club are not counted or '
      'listed. Inactive swimmers aren\'t listed, and the days they were '
      'inactive are not counted. Tap See all for each swimmer.';

  /// Chips to pick groups to combine: "Whole club" or any mix of groups.
  Widget _groupPicker(
    List<AttendanceRate> groups,
    void Function(VoidCallback) change,
  ) {
    return Column(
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
              selected: !groups.any((g) => _groups.contains(g.id)),
              onSelected: (_) => change(_groups.clear),
            ),
            for (final g in groups)
              FilterChip(
                label: Text(g.name),
                selected: _groups.contains(g.id),
                onSelected: (on) => change(() {
                  // Forget groups not shown in this period.
                  _groups.retainAll({for (final g in groups) g.id});
                  on ? _groups.add(g.id) : _groups.remove(g.id);
                  _slide = null; // show the new total
                }),
              ),
          ],
        ),
      ],
    );
  }

  /// [who] is "Whole club" or the combined groups, e.g. "Seniors + Juniors 2".
  /// [before] is the month before, counted the same way.
  Widget _body(
    BuildContext context,
    AttendanceDashboardData data,
    AttendanceDashboardData? before,
    String who, {
    required bool combined,
  }) {
    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          _pastMonth
              ? 'No attendance taken in $_when.'
              : 'No attendance taken $_when yet.',
        ),
      );
    }
    final lastMonth = _period == 'month'
        ? monthLabel(dashboardMonth(_monthsBack + 1).$1).split(' ').first
        : '';
    Widget slide(
      String? name,
      AttendanceSummary summary,
      AttendanceSummary? old,
    ) => _GroupSlide(
      name: name,
      summary: summary,
      change: rateChange(summary.percent, old?.percent, lastMonth),
      lateFilter: _lateFilter,
    );
    final slides = <({String? id, String label, Widget page})>[
      // With a single group the total would only say the same thing twice.
      if (data.groups.length != 1)
        (
          id: null,
          // Combined groups: their names are on the slide itself.
          label: combined ? 'Combined' : who,
          page: slide(combined ? who : null, data.club, before?.club),
        ),
      for (final g in data.groups)
        (
          id: g.id,
          label: g.name,
          page: slide(
            // No button says which group it is when there is only one.
            data.groups.length == 1 ? g.name : null,
            g.summary,
            before?.groups.where((b) => b.id == g.id).firstOrNull?.summary,
          ),
        ),
    ];
    final found = slides.indexWhere((s) => s.id == _slide);
    return _Slider(
      labels: [for (final s in slides) s.label],
      slides: [for (final s in slides) s.page],
      index: found < 0 ? 0 : found,
      onChanged: (i) => setState(() => _slide = slides[i].id),
    );
  }

  /// [rank] is the swimmer's place in the list (1, 2, 3...), shown in the
  /// circle so it isn't mistaken for their group's level.
  Widget _swimmerTile(
    AttendanceRate s,
    ColorScheme scheme,
    int rank, {
    bool medals = true,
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

  static Color? _colour(int? percent, ColorScheme scheme) {
    if (percent == null) return null;
    return percent < lowAttendancePercent
        ? BrandPalette.forBrightness(scheme.brightness).dangerText
        : BrandPalette.forBrightness(scheme.brightness).success;
  }
}

/// The rows for the period on screen, and for the month before it (null
/// when there is nothing to compare with).
typedef _Counts = ({
  List<AttendanceCountRow> rows,
  List<AttendanceCountRow>? before,

  /// Swimmers who train with another club: not in any total.
  Set<String> leftOut,

  /// Swimmers who are inactive: not in the lists.
  Set<String> unlisted,
});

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
    final p = BrandPalette.of(context);
    final c = summary.count;
    final meets = c('competition');
    final boxes = [
      (
        'Present',
        c('present') + meets,
        p.success,
        meets == 0 ? 'on time' : '$meets at meets',
      ),
      (
        lateFilterLabels[lateFilter]!,
        switch (lateFilter) {
          'late' => c('late'),
          'early_up' => c('early_up'),
          _ => c('late') + c('early_up') + c('dnf'),
        },
        p.text,
        summary.onTimeOnly ? 'count as missed' : summary.rules.partCounts,
      ),
      (
        'Absent',
        c('absent'),
        p.dangerText,
        summary.marks == 0
            ? 'none missed'
            : '${(c('absent') * 100 / summary.marks).round()}% missed',
      ),
      ('Excused', c('excused'), p.text, 'not counted'),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 440;
        final perRow = wide ? 4 : 2;
        return Column(
          children: [
            for (var i = 0; i < boxes.length; i += perRow)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + perRow; j++) ...[
                        if (j > i) const SizedBox(width: 8),
                        Expanded(child: _box(context, boxes[j], tall: wide)),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The number above its name when [tall], else beside it.
  Widget _box(
    BuildContext context,
    (String, int, Color, String) box, {
    required bool tall,
  }) {
    final text = Theme.of(context).textTheme;
    final (label, n, colour, hint) = box;
    final number = Text(
      '$n',
      style: text.headlineSmall?.copyWith(
        color: colour,
        fontSize: tall ? null : 20,
        fontWeight: FontWeight.w700,
      ),
    );
    final align = tall ? TextAlign.center : TextAlign.start;
    final words = [
      Text(label, textAlign: align, style: text.bodyMedium),
      Text(hint, textAlign: align, style: smallPrint(context)),
    ];
    return MergeSemantics(
      child: Container(
        padding: tall
            ? const EdgeInsets.symmetric(horizontal: 4, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: BrandPalette.of(context).panel,
          borderRadius: BorderRadius.circular(BrandRadius.md),
        ),
        child: tall
            ? Column(children: [number, ...words])
            : Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: words,
                    ),
                  ),
                  const SizedBox(width: 6),
                  number,
                ],
              ),
      ),
    );
  }
}

/// One slide: the whole club or one group, with its rate, a bar against
/// the goal and the four counts.
class _GroupSlide extends StatelessWidget {
  const _GroupSlide({
    required this.name,
    required this.summary,
    required this.change,
    required this.lateFilter,
  });

  /// Only when the buttons above don't say it.
  final String? name;
  final AttendanceSummary summary;

  /// "Up from 74% in November".
  final String? change;
  final String lateFilter;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final percent = summary.percent;
    // What the Late / Early-Up box is made of.
    final kinds = [
      for (final st in const ['late', 'early_up', 'dnf'])
        if (summary.count(st) > 0)
          '${attendanceLabel(st)} ${summary.count(st)}',
    ];
    final low = percent != null && percent < lowAttendancePercent;
    final colour = percent == null
        ? c.text
        : low
        ? c.dangerText
        : c.success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (name != null) Text(name!, style: text.titleSmall),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              percent == null ? '–' : '$percent%',
              style: text.displayMedium?.copyWith(color: colour, height: 1.1),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (change != null)
                    Text(
                      change!,
                      textAlign: TextAlign.end,
                      style: text.titleSmall,
                    ),
                  Text(
                    trainedLine(summary, sayHalf: false),
                    textAlign: TextAlign.end,
                    style: quietText(context),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        GoalBar(
          percent: percent ?? 0,
          goal: lowAttendancePercent,
          belowColour: c.dangerText,
        ),
        Stack(
          children: [
            Align(
              // About under the goal's line on the bar.
              alignment: Alignment(lowAttendancePercent / 50 - 1, 0),
              child: Text(
                '$lowAttendancePercent% goal',
                style: smallPrint(context),
              ),
            ),
            if (percent != null)
              Text(
                low ? 'Below goal' : 'On track',
                style: smallPrint(context)
                    .copyWith(color: colour, fontWeight: FontWeight.w600),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _MarkCounts(summary: summary, lateFilter: lateFilter),
        if (kinds.length > 1 || summary.count('dnf') > 0) ...[
          const SizedBox(height: 6),
          Text(kinds.join(' · '), style: smallPrint(context)),
        ],
      ],
    );
  }
}

/// How long the group buttons and the numbers take to slide.
const _slideTime = Duration(milliseconds: 350);

/// One slide at a time, picked with a row of [labels] on top (or by
/// swiping). As tall as the tallest slide, so
/// nothing jumps when changing.
class _Slider extends StatefulWidget {
  const _Slider({
    required this.labels,
    required this.slides,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final List<Widget> slides;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<_Slider> createState() => _SliderState();
}

class _SliderState extends State<_Slider> {
  late final _controller = PageController(initialPage: widget.index);
  late int _shown = widget.index;

  /// Sliding to a picked group: the ones passed on the way don't count.
  bool _sliding = false;

  void _show(int index) {
    if (index == _shown) return;
    _shown = index;
    widget.onChanged(index);
  }

  /// The numbers slide the same way as the row of buttons.
  Future<void> _slideTo(int index) async {
    _show(index);
    _sliding = true;
    await _controller.animateToPage(
      index,
      duration: _slideTime,
      curve: Curves.easeInOut,
    );
    // Another group was picked meanwhile: that slide finishes the job.
    if (!mounted || _shown != index) return;
    _sliding = false;
    // A finger stopped it halfway: show what is on screen.
    if (_controller.hasClients) _show(_controller.page!.round());
  }

  @override
  void didUpdateWidget(_Slider old) {
    super.didUpdateWidget(old);
    // The groups changed under us: go to where our slide is now.
    if (widget.index != _shown) {
      _shown = widget.index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_controller.hasClients) _controller.jumpToPage(_shown);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.slides;
    return Column(
      children: [
        if (slides.length > 1)
          _PickOne(
            labels: widget.labels,
            index: widget.index,
            onPicked: _slideTo,
          ),
        const SizedBox(height: 8),
        Stack(
          children: [
            // Every slide, unseen, only to make room for the tallest.
            for (final s in slides)
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: s,
              ),
            Positioned.fill(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                child: PageView(
                  controller: _controller,
                  onPageChanged: (i) {
                    if (!_sliding) _show(i);
                  },
                  children: slides,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Joined buttons that look like Week | Month | Season, but each only as
/// wide as its name. When they don't all fit they slide sideways, faded
/// at the edge where there are more, and the picked one moves to the
/// middle so its neighbours can be reached.
class _PickOne extends StatefulWidget {
  const _PickOne({
    required this.labels,
    required this.index,
    required this.onPicked,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onPicked;

  @override
  State<_PickOne> createState() => _PickOneState();
}

class _PickOneState extends State<_PickOne> {
  final _scroll = ScrollController();
  final _pickedKey = GlobalKey();
  bool _moreLeft = false;
  bool _moreRight = false;

  @override
  void initState() {
    super.initState();
    _centrePicked();
  }

  @override
  void didUpdateWidget(_PickOne old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _centrePicked();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _centrePicked() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final box = _pickedKey.currentContext?.findRenderObject();
    if (!mounted || box == null || !_scroll.hasClients) return;
    // Only this row: Scrollable.ensureVisible would move the whole
    // dashboard too.
    _scroll.position.ensureVisible(
      box,
      alignment: 0.5,
      duration: _slideTime,
      curve: Curves.easeInOut,
    );
  });

  bool _onMetrics(ScrollMetrics m) {
    final left = m.extentBefore > 1;
    final right = m.extentAfter > 1;
    if (left != _moreLeft || right != _moreRight) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _moreLeft = left;
          _moreRight = right;
        });
      });
    }
    return true; // not the dashboard's scrolling
  }

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _onMetrics(n.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => _onMetrics(n.metrics),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                colors: [
                  _moreLeft ? Colors.transparent : Colors.black,
                  Colors.black,
                  Colors.black,
                  _moreRight ? Colors.transparent : Colors.black,
                ],
                stops: const [0, 0.08, 0.92, 1],
              ).createShader(rect),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: PointerDeviceKind.values.toSet(),
                  scrollbars: false,
                ),
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: ToggleButtons(
                    isSelected: [
                      for (var i = 0; i < widget.labels.length; i++)
                        i == widget.index,
                    ],
                    onPressed: widget.onPicked,
                    constraints: const BoxConstraints(minHeight: tapHeight - 2),
                    borderRadius: BorderRadius.circular(BrandRadius.md),
                    borderColor: c.fieldBorder,
                    selectedBorderColor: c.fieldBorder,
                    color: c.text,
                    selectedColor: c.accent,
                    fillColor: c.blueTint,
                    textStyle: Theme.of(context).textTheme.labelLarge,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    children: [
                      for (final (i, label) in widget.labels.indexed)
                        Container(
                          key: i == widget.index ? _pickedKey : null,
                          height: tapHeight - 2,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          // Underlined too, not only blue.
                          foregroundDecoration: i == widget.index
                              ? BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: c.accent,
                                      width: 3,
                                    ),
                                  ),
                                )
                              : null,
                          child: Text(label),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One swimmer's row: place, name, a bar and the percentage.
class _RateTile extends StatelessWidget {
  const _RateTile({
    required this.rate,
    required this.subtitle,
    required this.rank,
    this.medals = false,
    this.colour,
    this.onTap,
  });
  final AttendanceRate rate;
  final String subtitle;
  final int rank; // place in the list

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
      leading: medals
          ? PlaceBadge(rank, radius: 16, otherColour: plain)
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
                        'most times first. '
                        '${AttendanceRules.shown.partSentence}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final (i, s) in list.indexed) widget.tile(s, i + 1),
        ],
      ),
    );
  }
}
