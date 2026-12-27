import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../screens/leaderboards_screen.dart';
import '../screens/team_bests_screen.dart';
import '../screens/team_records_screen.dart';
import '../settings/settings_button.dart';
import 'common.dart';
import 'place_badge.dart';

/// One page of a swipe card: the event, then its top 3 lines.
typedef SwipePage = (String title, List<Widget> lines);

/// Swipe left or right through events, one event per page, with arrows
/// and "3 / 18" underneath. Mouse dragging works too (web).
class SwipeEvents extends StatefulWidget {
  const SwipeEvents({super.key, required this.pages, required this.empty});
  final List<SwipePage> pages;

  /// Shown when there are no pages.
  final String empty;

  @override
  State<SwipeEvents> createState() => _SwipeEventsState();
}

class _SwipeEventsState extends State<SwipeEvents> {
  final _controller = PageController();
  int _index = 0;
  String? _title; // the event on screen, kept when the filters change

  /// Tall enough for the longest page (ties can make more than 3 lines).
  double get _height {
    final most = widget.pages.fold(
      0,
      (n, p) => p.$2.length > n ? p.$2.length : n,
    );
    return 48.0 + 52.0 * most.clamp(1, 6);
  }

  @override
  void didUpdateWidget(SwipeEvents old) {
    super.didUpdateWidget(old);
    // Stay on the same event when it is still there; else go to the first.
    final found = widget.pages.indexWhere((p) => p.$1 == _title);
    final index = found < 0 ? 0 : found;
    if (index != _index || found < 0) {
      _index = index;
      _title = widget.pages.isEmpty ? null : widget.pages[index].$1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_controller.hasClients) _controller.jumpToPage(index);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int index) => _controller.animateToPage(
    index,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    if (pages.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(widget.empty),
      );
    }
    _title ??= pages.first.$1;
    final theme = Theme.of(context);
    final index = _index.clamp(0, pages.length - 1);
    return Column(
      children: [
        SizedBox(
          height: _height,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.trackpad,
                PointerDeviceKind.stylus,
              },
            ),
            child: PageView.builder(
              controller: _controller,
              itemCount: pages.length,
              onPageChanged: (i) => setState(() {
                _index = i;
                _title = pages[i].$1;
              }),
              itemBuilder: (context, i) => Card.filled(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(
                          pages[i].$1,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      ...pages[i].$2,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous event',
              onPressed: index > 0 ? () => _go(index - 1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${index + 1} / ${pages.length}'),
            IconButton(
              tooltip: 'Next event',
              onPressed: index < pages.length - 1 ? () => _go(index + 1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    );
  }
}

/// "1  29.90 - Ana Reyes" with "(Meet - Date)" underneath.
Widget placeLine({
  required int place,
  required int timeCs,
  required String name,
  required String meet,
  required DateTime date,
  DateTime? endDate,
}) => ListTile(
  dense: true,
  visualDensity: const VisualDensity(vertical: -4),
  leading: PlaceBadge(place, radius: 12),
  minLeadingWidth: 24,
  title: Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: formatSwimTime(timeCs),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        TextSpan(text: ' - $name'),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
  subtitle: Text(
    '(${tidyMeetName(meet)} - ${formatDateRange(date, endDate)})',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
);

/// The card's heading, with a "See all" button to the full screen on the
/// right when there is one.
Widget _heading(BuildContext context, String title, VoidCallback? onOpen) =>
    Padding(
      padding: EdgeInsets.fromLTRB(16, onOpen == null ? 12 : 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (onOpen != null)
            TextButton(onPressed: onOpen, child: const Text('See all')),
        ],
      ),
    );

/// One dashboard card: an outlined box around a section.
Widget _panel(List<Widget> children) => Card.outlined(
  margin: EdgeInsets.zero,
  clipBehavior: Clip.antiAlias,
  child: Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  ),
);

/// Screens at least this wide show two cards next to each other.
const sideBySideWidth = 760.0;

/// A titled row of two dashboard cards: next to each other on wide
/// screens, one above the other on phones.
class SideBySide extends StatelessWidget {
  const SideBySide({super.key, this.title, required this.left, this.right});
  final String? title;
  final Widget left;

  /// Nothing on the right: [left] takes the whole width.
  final Widget? right;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                title!,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          LayoutBuilder(
            builder: (context, box) => right == null
                ? left
                : box.maxWidth >= sideBySideWidth
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 12),
                      Expanded(child: right!),
                    ],
                  )
                : Column(children: [left, const SizedBox(height: 12), right!]),
          ),
        ],
      ),
    );
  }
}

const _compact = VisualDensity(horizontal: -2, vertical: -3);

const _bothGenders = [('female', 'Female'), ('male', 'Male')];
const _relayGenders = [..._bothGenders, ('mixed', 'Mixed')];

/// LCM / SCM and Female / Male (/ Mixed) switches for the swipe cards,
/// plus the age menu when there is one.
Widget _switches({
  required String course,
  required ValueChanged<String> onCourse,
  required String gender,
  required ValueChanged<String> onGender,
  List<(String, String)> genders = _bothGenders,
  Widget? age,
}) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
  // Full width, so the switches always start at the card's left edge.
  child: SizedBox(
    width: double.infinity,
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<String>(
          style: const ButtonStyle(visualDensity: _compact),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'lcm', label: Text('LCM')),
            ButtonSegment(value: 'scm', label: Text('SCM')),
          ],
          selected: {course},
          onSelectionChanged: (s) => onCourse(s.first),
        ),
        SegmentedButton<String>(
          style: const ButtonStyle(visualDensity: _compact),
          showSelectedIcon: false,
          segments: [
            for (final (value, label) in genders)
              ButtonSegment(value: value, label: Text(label)),
          ],
          selected: {gender},
          onSelectionChanged: (s) => onGender(s.first),
        ),
        ?age,
      ],
    ),
  ),
);

/// The relay Age picker: All-time, 12 & Under, 13 & Over.
Widget _relayCategoryPicker(String? value, ValueChanged<String?> onPick) =>
    DropdownMenu<String?>(
      key: ValueKey('relay-category-$value'),
      width: 150,
      requestFocusOnTap: false,
      inputDecorationTheme: const InputDecorationTheme(isDense: true),
      label: const Text('Age'),
      initialSelection: value,
      dropdownMenuEntries: [
        const DropdownMenuEntry(value: null, label: 'All-time'),
        for (final (v, label) in relayCategories)
          DropdownMenuEntry(value: v, label: label),
      ],
      onSelected: onPick,
    );

/// A relay's swimmers for a swipe card line: "Ana Lee, Bea Cruz, ...".
String _relayNames(RelayRecord r) =>
    r.swimmers.isEmpty ? 'Relay team' : r.swimmers.join(', ');

/// Hall of Fame on the dashboard: course, gender and age on top, then
/// swipe through the events, each with its top 3.
class TeamRecordsCard extends StatefulWidget {
  const TeamRecordsCard({super.key, required this.club, this.refreshCount = 0});
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<TeamRecordsCard> createState() => _TeamRecordsCardState();
}

class _TeamRecordsCardState extends State<TeamRecordsCard> {
  late Future<List<TeamRecord>> _records = _load();
  String _course = 'lcm';
  String _gender = 'female';
  int? _age; // null = all-time

  Future<List<TeamRecord>> _load() async {
    // Page by page: a club's records can pass Supabase's 1000-row limit.
    final rows = await rpcAllRows(
      'team_records',
      params: {'p_club_id': widget.club.clubId},
    );
    return [for (final r in rows) TeamRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(TeamRecordsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _records = _load();
  }

  @override
  Widget build(BuildContext context) {
    return _panel([
      _heading(
        context,
        'Hall of Fame',
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TeamRecordsScreen(club: widget.club),
          ),
        ),
      ),
      FutureBuilder<List<TeamRecord>>(
        future: _records,
        builder: (context, snapshot) {
          final records = snapshot.data;
          if (records == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _records = _load()),
            );
          }
          final ages = recordAges(records, _gender);
          if (_age != null && !ages.contains(_age)) _age = null;
          final pages = [
            for (final (event, list) in recordsByEvent(
              records,
              course: _course,
              gender: _gender,
              age: _age,
            ))
              (
                event.label,
                [
                  for (final r in list)
                    placeLine(
                      place: r.place,
                      timeCs: r.timeCs,
                      name: r.swimmerName,
                      meet: r.meetName,
                      date: r.date,
                      endDate: r.endDate,
                    ),
                ],
              ),
          ];
          return Column(
            children: [
              _switches(
                course: _course,
                onCourse: (c) => setState(() => _course = c),
                gender: _gender,
                onGender: (g) => setState(() => _gender = g),
                age: DropdownMenu<int?>(
                  key: ValueKey('age-$_gender-${ages.join(',')}'),
                  width: 140,
                  inputDecorationTheme: const InputDecorationTheme(
                    isDense: true,
                  ),
                  label: const Text('Age'),
                  initialSelection: _age,
                  dropdownMenuEntries: [
                    const DropdownMenuEntry(value: null, label: 'All-time'),
                    for (final a in ages)
                      DropdownMenuEntry(value: a, label: 'Age $a'),
                  ],
                  onSelected: (v) => setState(() => _age = v),
                ),
              ),
              SwipeEvents(
                pages: pages,
                empty: 'No ${_course.toUpperCase()} records here yet.',
              ),
            ],
          );
        },
      ),
    ]);
  }
}

class _BestsData {
  _BestsData(this.results, this.swimmers);
  final List<SwimResult> results;
  final List<Swimmer> swimmers; // active swimmers
}

/// Team Rankings on the dashboard, in the same style as Hall of Fame: the
/// fastest 3 swimmers in the club now, per event.
class TeamBestsCard extends StatefulWidget {
  const TeamBestsCard({super.key, required this.club, this.refreshCount = 0});
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<TeamBestsCard> createState() => _TeamBestsCardState();
}

class _TeamBestsCardState extends State<TeamBestsCard> {
  late Future<_BestsData> _data = _load();
  String _course = 'lcm';
  String _gender = 'female';
  int? _ageGroup; // index into ageGroups; null = all ages

  Future<_BestsData> _load() async {
    final rows = await Future.wait([
      _bestTimes(),
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.club.clubId)
          .eq('status', 'active'),
    ]);
    return _BestsData(
      [for (final r in rows[0]) SwimResult.fromRow(r)],
      [for (final r in rows[1]) Swimmer.fromRow(r)],
    );
  }

  /// Each current swimmer's best time per event. Asks the database for
  /// just the bests (club_best_times), page by page, because Supabase
  /// sends at most 1000 rows at once. Falls back to every time in the
  /// club if that SQL step hasn't been run yet.
  Future<List<Map<String, dynamic>>> _bestTimes() async {
    try {
      return await rpcAllRows(
        'club_best_times',
        params: {'p_club_id': widget.club.clubId},
      );
    } on PostgrestException {
      return selectAllRows(
        () => db
            .from('swim_results')
            .select(swimResultColumns)
            .eq('club_id', widget.club.clubId)
            .order('id'),
      );
    }
  }

  @override
  void didUpdateWidget(TeamBestsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return _panel([
      _heading(
        context,
        'Team Rankings',
        () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TeamBestsScreen(club: widget.club)),
        ),
      ),
      FutureBuilder<_BestsData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _data = _load()),
            );
          }
          final pages = [
            for (final (event, list) in teamBestsByEvent(
              data.results,
              data.swimmers,
              course: _course,
              gender: _gender,
              ageGroup: _ageGroup,
            ))
              (
                event.label,
                [
                  for (final t in list)
                    placeLine(
                      place: t.place,
                      timeCs: t.best.timeCs,
                      name: t.swimmer.listName,
                      meet: t.best.meetName,
                      date: t.best.date,
                      endDate: t.best.endDate,
                    ),
                ],
              ),
          ];
          return Column(
            children: [
              _switches(
                course: _course,
                onCourse: (c) => setState(() => _course = c),
                gender: _gender,
                onGender: (g) => setState(() => _gender = g),
                age: DropdownMenu<int?>(
                  width: 140,
                  inputDecorationTheme: const InputDecorationTheme(
                    isDense: true,
                  ),
                  label: const Text('Age'),
                  initialSelection: _ageGroup,
                  dropdownMenuEntries: [
                    const DropdownMenuEntry(value: null, label: 'All ages'),
                    for (final (i, a) in ageGroups.indexed)
                      DropdownMenuEntry(value: i, label: a.$1),
                  ],
                  onSelected: (v) => setState(() => _ageGroup = v),
                ),
              ),
              SwipeEvents(
                pages: pages,
                empty:
                    'No ${_course.toUpperCase()} times for these swimmers '
                    'yet.',
              ),
            ],
          );
        },
      ),
    ]);
  }
}

/// Hall of Fame relays on the dashboard: the club's 3 fastest relays ever
/// in each relay event, for one course and Female / Male / Mixed.
class RelayRecordsCard extends StatefulWidget {
  const RelayRecordsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<RelayRecordsCard> createState() => _RelayRecordsCardState();
}

class _RelayRecordsCardState extends State<RelayRecordsCard> {
  late Future<List<RelayRecord>> _relays = _load();
  String _course = 'lcm';
  String _gender = 'female';
  String? _category; // '12U' or '13O'; null = all relays

  /// The top 3 in each age category, or null until that SQL step is run.
  List<RelayRecord>? _byCategory;

  Future<List<RelayRecord>> _load() async {
    final rows = await rpcAllRows(
      'team_relay_records',
      params: {'p_club_id': widget.club.clubId},
    );
    try {
      _byCategory = [
        for (final r in await rpcAllRows(
          'team_relay_category_records',
          params: {'p_club_id': widget.club.clubId},
        ))
          RelayRecord.fromRow(r),
      ];
    } on PostgrestException {
      _byCategory = null;
    }
    return [for (final r in rows) RelayRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(RelayRecordsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _relays = _load();
  }

  @override
  Widget build(BuildContext context) {
    return _panel([
      _heading(
        context,
        'Hall of Fame',
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TeamRecordsScreen(club: widget.club, relays: true),
          ),
        ),
      ),
      FutureBuilder<List<RelayRecord>>(
        future: _relays,
        builder: (context, snapshot) {
          final relays = snapshot.data;
          if (relays == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _relays = _load()),
            );
          }
          return Column(
            children: [
              _switches(
                course: _course,
                onCourse: (c) => setState(() => _course = c),
                gender: _gender,
                onGender: (g) => setState(() => _gender = g),
                genders: _relayGenders,
                age: _byCategory == null
                    ? null
                    : _relayCategoryPicker(
                        _category,
                        (v) => setState(() => _category = v),
                      ),
              ),
              SwipeEvents(
                pages: _relayPages(
                  relaysByEvent(
                    _category == null || _byCategory == null
                        ? relays
                        : _byCategory!.where((r) => r.category == _category),
                    course: _course,
                    gender: _gender,
                  ),
                ),
                empty: 'No ${_course.toUpperCase()} relays here yet.',
              ),
            ],
          );
        },
      ),
    ]);
  }
}

/// Swipe pages for relay events: each relay's place, time and swimmers.
List<SwipePage> _relayPages(List<(String, List<RelayRecord>)> groups) => [
  for (final (label, list) in groups)
    (
      label,
      [
        for (final r in list)
          placeLine(
            place: r.place,
            timeCs: r.timeCs,
            name: _relayNames(r),
            meet: r.meetName,
            date: r.date,
            endDate: r.endDate,
          ),
      ],
    ),
];

class _RelayData {
  _RelayData(this.relays, this.swimmers);
  final List<RelayRecord> relays;
  final List<Swimmer> swimmers; // active swimmers
}

/// Team Rankings relays on the dashboard: the fastest relays swum by
/// swimmers who are all still in the club, top 3 per relay event.
class RelayRankingsCard extends StatefulWidget {
  const RelayRankingsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.gender = 'female',
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  /// The gender it opens on.
  final String gender;

  @override
  State<RelayRankingsCard> createState() => _RelayRankingsCardState();
}

class _RelayRankingsCardState extends State<RelayRankingsCard> {
  late Future<_RelayData> _data = _load();
  String _course = 'lcm';
  late String _gender = widget.gender;
  String? _category; // '12U' or '13O'; null = all relays

  Future<_RelayData> _load() async {
    final rows = await Future.wait([
      // Page by page: Supabase sends at most 1000 rows at once.
      selectAllRows(
        () => db
            .from('relay_results')
            .select(relayResultColumns)
            .eq('club_id', widget.club.clubId)
            .order('id'),
      ),
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.club.clubId)
          .eq('status', 'active'),
    ]);
    return _RelayData(
      [for (final r in rows[0]) RelayRecord.fromRelayRow(r)],
      [for (final r in rows[1]) Swimmer.fromRow(r)],
    );
  }

  @override
  void didUpdateWidget(RelayRankingsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return _panel([
      _heading(context, 'Team Rankings', null),
      FutureBuilder<_RelayData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _data = _load()),
            );
          }
          return Column(
            children: [
              _switches(
                course: _course,
                onCourse: (c) => setState(() => _course = c),
                gender: _gender,
                onGender: (g) => setState(() => _gender = g),
                genders: _relayGenders,
                age: _relayCategoryPicker(
                  _category,
                  (v) => setState(() => _category = v),
                ),
              ),
              SwipeEvents(
                pages: _relayPages(
                  teamRelayRankings(
                    data.relays,
                    data.swimmers,
                    course: _course,
                    gender: _gender,
                    category: _category,
                  ),
                ),
                empty:
                    'No ${_course.toUpperCase()} relays by today\'s '
                    'swimmers yet.',
              ),
            ],
          );
        },
      ),
    ]);
  }
}

class _Boards {
  _Boards(this.attendance, this.improvement, this.namesHidden);
  final List<LeaderboardRow> attendance;
  final List<LeaderboardRow> improvement;
  final bool namesHidden;
}

/// The season leaderboards on the dashboard: the top 5 for on-time
/// attendance or most improved this season. While a coach has hidden the
/// names for the awards, they show blurred here too (tap to reveal).
class LeaderboardsCard extends StatefulWidget {
  const LeaderboardsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<LeaderboardsCard> createState() => _LeaderboardsCardState();
}

class _LeaderboardsCardState extends State<LeaderboardsCard>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _boards = _load();

  late Future<_Boards> _boards = _load();
  bool _improved = false; // false = attendance board
  final Set<String> _revealed = {}; // names tapped open

  static const _top = 5;

  Future<_Boards> _load() async {
    final params = {
      'p_club_id': widget.club.clubId,
      'p_year': DateTime.now().year,
    };
    final results = await Future.wait<dynamic>([
      db.rpc('season_attendance_leaderboard', params: params),
      db.rpc('season_improvement_leaderboard', params: params),
      db
          .from('clubs')
          .select('leaderboard_names_hidden')
          .eq('id', widget.club.clubId)
          .maybeSingle(),
    ]);
    final hidden = (results[2] as Map?)?['leaderboard_names_hidden'] == true;
    final coach = widget.club.isCoach;
    return _Boards(
      leaderboardRows(results[0] as List, namesHidden: hidden, isCoach: coach),
      leaderboardRows(results[1] as List, namesHidden: hidden, isCoach: coach),
      hidden,
    );
  }

  @override
  void didUpdateWidget(LeaderboardsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _boards = _load();
  }

  @override
  Widget build(BuildContext context) {
    return _panel([
      _heading(
        context,
        'Leaderboards, season ${DateTime.now().year}',
        () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LeaderboardsScreen(club: widget.club),
            ),
          );
          // The names may have been hidden or shown there.
          if (mounted) setState(() => _boards = _load());
        },
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: SegmentedButton<bool>(
          style: const ButtonStyle(visualDensity: _compact),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Attendance')),
            ButtonSegment(value: true, label: Text('Most improved')),
          ],
          selected: {_improved},
          onSelectionChanged: (s) => setState(() => _improved = s.first),
        ),
      ),
      FutureBuilder<_Boards>(
        future: _boards,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _boards = _load()),
            );
          }
          final rows = _improved ? data.improvement : data.attendance;
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                _improved
                    ? 'No faster swims at meets this season yet.'
                    : 'No attendance marked this season yet.',
              ),
            );
          }
          return Column(
            children: [
              if (data.namesHidden)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(
                    children: [
                      const Icon(Icons.visibility_off_outlined, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.club.isCoach
                              ? 'Names hidden for the awards. Tap one to '
                                    'reveal it.'
                              : 'Names are hidden until the awards.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              for (final r in rows.take(_top))
                LeaderboardLine(
                  key: ValueKey('dash-board-${r.place}-${r.swimmerId}'),
                  row: r,
                  improved: _improved,
                  dense: true,
                  blurred:
                      r.nameHidden ||
                      (data.namesHidden && !_revealed.contains(r.swimmerId)),
                  onReveal: widget.club.isCoach
                      ? () => setState(() => _revealed.add(r.swimmerId ?? ''))
                      : null,
                ),
            ],
          );
        },
      ),
    ]);
  }
}

/// Hall of Fame, Team Rankings and the season leaderboards as dashboard
/// cards, for the coaches' dashboard. Two rows (individual events, relay
/// events), each with Hall of Fame next to Team Rankings, then
/// Leaderboards. Swimmers and parents get [ClubBoardLinks] instead.
class ClubBoards extends StatelessWidget {
  const ClubBoards({super.key, required this.club, this.refreshCount = 0});
  final Membership club;

  /// Goes up when the screen is pulled down to refresh.
  final int refreshCount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SideBySide(
          title: 'Individual events',
          left: TeamRecordsCard(club: club, refreshCount: refreshCount),
          right: TeamBestsCard(club: club, refreshCount: refreshCount),
        ),
        const SizedBox(height: 20),
        SideBySide(
          title: 'Relay events',
          left: RelayRecordsCard(club: club, refreshCount: refreshCount),
          right: RelayRankingsCard(club: club, refreshCount: refreshCount),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: LeaderboardsCard(club: club, refreshCount: refreshCount),
        ),
      ],
    );
  }
}

/// The Team tab's rows for swimmers and parents: Hall of Fame, then (for
/// swimmers) Team Rankings and Relay rankings. Each opens full screen on
/// [gender]. Parents don't get the rankings ([showRankings] false).
class ClubBoardLinks extends StatelessWidget {
  const ClubBoardLinks({
    super.key,
    required this.club,
    required this.gender,
    required this.showRankings,
  });
  final Membership club;
  final String gender;
  final bool showRankings;

  @override
  Widget build(BuildContext context) {
    final colour = Theme.of(context).colorScheme.primary;
    Widget row(
      IconData icon,
      String title,
      String subtitle,
      WidgetBuilder page,
    ) => ListTile(
      leading: Icon(icon, color: colour),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: page)),
    );
    return _panel([
      row(
        Icons.emoji_events_outlined,
        'Hall of Fame',
        'The club\'s fastest times ever, with relays',
        (_) => TeamRecordsScreen(club: club, gender: gender),
      ),
      if (showRankings) ...[
        row(
          Icons.format_list_numbered,
          'Team Rankings',
          'The fastest swimmers in the club now',
          (_) => TeamBestsScreen(club: club, gender: gender),
        ),
        row(
          Icons.groups_outlined,
          'Relay rankings',
          'The fastest relays by today\'s swimmers',
          (_) => Scaffold(
            appBar: AppBar(
              actions: const [TopBarEnd()],
              title: const Text('Relay rankings'),
            ),
            body: PageWidth(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [RelayRankingsCard(club: club, gender: gender)],
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}
