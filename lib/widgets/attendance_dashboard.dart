import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../screens/athlete_attendance_screen.dart';
import 'common.dart';
import 'place_badge.dart';
import 'swimmer_attendance.dart';

/// The coach's attendance summary at the top of the Today tab: the club's
/// attendance rate for this week, any month (arrows to go back) or this
/// season, one slide for the whole club and one for each group. "See all"
/// lists every swimmer; "Options" holds the other ways to count.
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
  late Future<List<AttendanceCountRow>> _data = _load();

  /// "All who trained" (false) or "On time only" (true, for awards).
  bool _onTimeOnly = false;

  /// Groups combined into one result. Empty = the whole club.
  final Set<String> _groups = {};

  /// What the Late / Early-Up box counts: 'both', 'late' or 'early_up'.
  String _lateFilter = 'both';

  /// The slide on screen: a group's id, or null for the first slide.
  String? _slide;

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
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: FutureBuilder<List<AttendanceCountRow>>(
          future: _data,
          builder: (context, snapshot) {
            final rows = snapshot.data;
            final loading =
                rows == null ||
                snapshot.connectionState == ConnectionState.waiting;
            // Every group with marks in this period, for the picker.
            final allGroups = loading
                ? const <AttendanceRate>[]
                : AttendanceDashboardData(rows).groups;
            final picked = {
              for (final g in allGroups)
                if (_groups.contains(g.id)) g.id,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titleRow(context, allGroups),
                _periodRow(context),
                if (loading)
                  LoadState(error: snapshot.error, onRetry: _reload)
                else
                  _body(
                    context,
                    AttendanceDashboardData(
                      rows,
                      onTimeOnly: _onTimeOnly,
                      groupIds: picked,
                    ),
                    picked.isEmpty
                        ? 'Whole club'
                        : [
                            for (final g in allGroups)
                              if (picked.contains(g.id)) g.name,
                          ].join(' + '),
                    combined: picked.length > 1,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Attendance summary',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton.icon(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            icon: Badge(
              isLabelVisible: changed,
              child: const Icon(Icons.tune, size: 18),
            ),
            label: const Text('Options'),
            onPressed: () => _openOptions(allGroups),
          ),
        ],
      ),
    );
  }

  /// Week, month or season, with arrows to earlier months.
  Widget _periodRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        width: double.infinity,
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          children: [
            SegmentedButton<String>(
              style: const ButtonStyle(
                visualDensity: VisualDensity(horizontal: -2, vertical: -3),
              ),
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
            if (_period == 'month')
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Earlier month',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _changeMonth(1),
                  ),
                  Flexible(
                    child: Text(
                      monthLabel(dashboardMonth(_monthsBack).$1),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Later month',
                    icon: const Icon(Icons.chevron_right),
                    // Can't go past this month.
                    onPressed: _monthsBack == 0 ? null : () => _changeMonth(-1),
                  ),
                ],
              ),
          ],
        ),
      ),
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
                'trained: Competition counts as present. Late, '
                'Early-Up and Did not finish count as present but '
                'only as half.'} Excused '
      'sessions are not counted. $extraSessionRule Below $lowAttendancePercent% is '
      'shown in red. Late / Early-Up also counts Did not finish '
      '(pick Late only or Early-Up only to count just that). '
      'Tap See all for each swimmer.';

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
  Widget _body(
    BuildContext context,
    AttendanceDashboardData data,
    String who, {
    required bool combined,
  }) {
    final scheme = Theme.of(context).colorScheme;
    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Text(
          _pastMonth
              ? 'No attendance taken in $_when.'
              : 'No attendance taken $_when yet.',
        ),
      );
    }
    final lateLabel = lateFilterLabels[_lateFilter]!;
    Widget slide(Widget badge, String name, AttendanceSummary summary) =>
        _GroupSlide(
          badge: badge,
          name: name,
          summary: summary,
          colour: _colour(summary.percent, scheme),
          lateFilter: _lateFilter,
        );
    final slides = <({String? id, String label, Widget page})>[
      // With a single group the total would only say the same thing twice.
      if (data.groups.length != 1)
        (
          id: null,
          // Combined groups: their names are on the slide itself.
          label: combined ? 'Combined' : who,
          page: slide(
            CircleAvatar(
              backgroundColor: scheme.surfaceContainerHighest,
              foregroundColor: scheme.onSurfaceVariant,
              child: const Icon(Icons.groups),
            ),
            who,
            data.club,
          ),
        ),
      for (final g in data.groups)
        (
          id: g.id,
          label: g.name,
          page: slide(
            LevelBadge(level: g.level, colour: g.colour),
            g.name,
            g.summary,
          ),
        ),
    ];
    final found = slides.indexWhere((s) => s.id == _slide);
    return _Slider(
      labels: [for (final s in slides) s.label],
      slides: [for (final s in slides) s.page],
      index: found < 0 ? 0 : found,
      onChanged: (i) => setState(() => _slide = slides[i].id),
      buttons: [
        if (data.swimmers.isNotEmpty)
          SeeAllButton(
            count: data.swimmers.length,
            title: 'Attendance, $_when',
            page: Column(
              children: [
                // Highest first.
                for (final (i, s) in data.highestFirst.indexed)
                  _swimmerTile(s, scheme, i + 1),
              ],
            ),
          ),
        if (data.lateOrEarlyUp(_lateFilter).isNotEmpty)
          TextButton(
            child: Text(lateLabel),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => _LateEarlyUpPage(
                  data: data,
                  when: _when,
                  initialFilter: _lateFilter,
                  // Most times late first: a count, not a prize, so no medals.
                  tile: (s, i) => _swimmerTile(s, scheme, i, medals: false),
                ),
              ),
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
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
      ),
    );
  }
}

/// One slide: the whole club or one group, with its rate, a bar, the four
/// counts and every kind of mark.
class _GroupSlide extends StatelessWidget {
  const _GroupSlide({
    required this.badge,
    required this.name,
    required this.summary,
    required this.colour,
    required this.lateFilter,
  });
  final Widget badge;
  final String name;
  final AttendanceSummary summary;
  final Color? colour;
  final String lateFilter;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = summary.percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  badge,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: text.titleSmall),
                        Text(trainedLine(summary), style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    percent == null ? '–' : '$percent%',
                    style: text.headlineSmall?.copyWith(color: colour),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: percent == null ? 0 : percent / 100,
                color: colour,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
            ],
          ),
        ),
        _MarkCounts(summary: summary, lateFilter: lateFilter),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(marksBreakdown(summary), style: text.bodySmall),
        ),
      ],
    );
  }
}

/// How long the group buttons and the numbers take to slide.
const _slideTime = Duration(milliseconds: 350);

/// One slide at a time, picked with a row of [labels] on top (or by
/// swiping), with [buttons] underneath. As tall as the tallest slide, so
/// nothing jumps when changing.
class _Slider extends StatefulWidget {
  const _Slider({
    required this.labels,
    required this.slides,
    required this.index,
    required this.onChanged,
    required this.buttons,
  });
  final List<String> labels;
  final List<Widget> slides;
  final int index;
  final ValueChanged<int> onChanged;
  final List<Widget> buttons;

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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(children: widget.buttons),
          ),
        ),
      ],
    );
  }
}

/// Joined buttons that look like week | month | season, but each only as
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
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
                    constraints: const BoxConstraints(minHeight: 32),
                    borderRadius: BorderRadius.circular(BrandRadius.sm),
                    borderColor: c.borderStrong,
                    selectedBorderColor: c.borderStrong,
                    color: c.text,
                    selectedColor: c.accent,
                    fillColor: c.blueTint,
                    textStyle: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(fontSize: 13),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    children: [
                      for (final (i, label) in widget.labels.indexed)
                        Padding(
                          key: i == widget.index ? _pickedKey : null,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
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
