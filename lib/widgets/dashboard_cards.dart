import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../screens/team_bests_screen.dart';
import '../screens/team_records_screen.dart';
import 'common.dart';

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
              itemBuilder: (context, i) => Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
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
  leading: CircleAvatar(radius: 12, child: Text('$place')),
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
    '($meet - ${formatDateRange(date, endDate)})',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
);

/// The section heading with a button to the full screen on the right.
Widget _heading(BuildContext context, String title, VoidCallback onOpen) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          TextButton(onPressed: onOpen, child: const Text('See all')),
        ],
      ),
    );

const _compact = VisualDensity(horizontal: -2, vertical: -3);

/// LCM / SCM and Female / Male switches for the swipe cards.
Widget _switches({
  required String course,
  required ValueChanged<String> onCourse,
  required String gender,
  required ValueChanged<String> onGender,
  required Widget age,
}) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
        segments: const [
          ButtonSegment(value: 'female', label: Text('Female')),
          ButtonSegment(value: 'male', label: Text('Male')),
        ],
        selected: {gender},
        onSelectionChanged: (s) => onGender(s.first),
      ),
      age,
    ],
  ),
);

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
    final rows = await db.rpc(
      'team_records',
      params: {'p_club_id': widget.club.clubId},
    );
    return [for (final r in rows as List) TeamRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(TeamRecordsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _records = _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
      ],
    );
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
      db
          .from('swim_results')
          .select(swimResultColumns)
          .eq('club_id', widget.club.clubId),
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

  @override
  void didUpdateWidget(TeamBestsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          context,
          'Team Rankings',
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TeamBestsScreen(club: widget.club),
            ),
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
                        name: t.swimmer.fullName,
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
      ],
    );
  }
}
