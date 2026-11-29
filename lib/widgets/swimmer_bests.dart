import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../screens/time_form.dart';
import 'common.dart';
import 'times_chart.dart';

/// One swimmer's personal bests, with an LCM / SCM toggle: one line per
/// event with the best Time, Meet and Date, and a NEW tag for PBs from
/// the last 30 days. Tap an event to see every swim in it.
/// Coaches (when [club] is a coach membership) also get "Add a time",
/// and can tap a swim to fix or delete it.
///
/// Below the bests: unofficial times typed in by a parent. Only coaches,
/// the swimmer and their parents see these. Parents get "Add an
/// unofficial time" and can fix their own; coaches can make one official.
class SwimmerBests extends StatefulWidget {
  const SwimmerBests({super.key, required this.swimmer, required this.club});
  final Swimmer swimmer;
  final Membership club;

  @override
  State<SwimmerBests> createState() => _SwimmerBestsState();
}

class _SwimmerBestsState extends State<SwimmerBests> {
  late Future<List<SwimResult>> _results = _load();

  /// Parent-entered times, newest first (empty for teammates).
  List<SwimResult> _unofficial = const [];
  String _course = 'lcm';
  bool _courseChosen = false;

  bool get _isCoach => widget.club.isCoach;
  bool get _isParent => widget.club.role == 'parent';

  Future<List<SwimResult>> _load() async {
    final results = await Future.wait([
      db
          .from('swim_results')
          .select(swimResultColumns)
          .eq('swimmer_id', widget.swimmer.id),
      db
          .from('unofficial_times')
          .select(unofficialTimeColumns)
          .eq('swimmer_id', widget.swimmer.id)
          .order('created_at', ascending: false),
    ]);
    final list = [for (final r in results[0]) SwimResult.fromRow(r)];
    _unofficial = [for (final r in results[1]) SwimResult.fromUnofficialRow(r)];
    // Open on the course with times, if only one has any.
    if (!_courseChosen &&
        list.isNotEmpty &&
        !list.any((r) => r.course == _course)) {
      _course = list.first.course;
    }
    return list;
  }

  void _refresh() => setState(() => _results = _load());

  @override
  void didUpdateWidget(SwimmerBests old) {
    super.didUpdateWidget(old);
    if (old.swimmer.id != widget.swimmer.id) {
      _courseChosen = false;
      _course = 'lcm';
      _results = _load();
    }
  }

  Future<void> _add() async {
    final changed = await openTimeForm(
      context,
      club: widget.club,
      swimmers: [widget.swimmer],
      course: _course,
    );
    if (changed && mounted) _refresh();
  }

  /// A parent adds an unofficial time, or opens one (parent: fix or
  /// delete; coach: make official or delete).
  Future<void> _openUnofficial({SwimResult? result}) async {
    final changed = await openTimeForm(
      context,
      club: widget.club,
      swimmers: [widget.swimmer],
      result: result,
      course: result?.course ?? _course,
      unofficial: true,
    );
    if (changed && mounted) _refresh();
  }

  Future<void> _openEvent(
    List<SwimResult> all,
    SwimEvent event,
    String course,
  ) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _EventSwimsScreen(
          club: widget.club,
          swimmer: widget.swimmer,
          course: course,
          event: event,
          swims: swimsIn(all, course, event),
        ),
      ),
    );
    if (changed == true && mounted) _refresh();
  }

  /// Screens at least this wide show LCM and SCM side by side.
  static const _twoTablesWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SwimResult>>(
      future: _results,
      builder: (context, snapshot) {
        final all = snapshot.data;
        if (all == null) {
          return LoadState(error: snapshot.error, onRetry: _refresh);
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= _twoTablesWidth;
            final footer = [
              if (all.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text('NEW = best time set in the last 30 days.'),
                ),
              if (_isCoach)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: FilledButton.tonalIcon(
                    onPressed: _add,
                    icon: const Icon(Icons.add),
                    label: const Text('Add a time'),
                  ),
                ),
              ..._unofficialSection(),
            ];
            if (wide) {
              // Two tables side by side: LCM on the left, SCM on the right.
              return Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final c in courses)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      8,
                                      16,
                                      4,
                                    ),
                                    child: Text(
                                      courseShort(c),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  ..._rows(all, c),
                                ],
                              ),
                            ),
                        ],
                      ),
                      ...footer,
                    ],
                  ),
                ),
              );
            }
            // Phones: one table with an LCM / SCM switch.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity(
                        horizontal: -2,
                        vertical: -3,
                      ),
                    ),
                    segments: [
                      for (final c in courses)
                        ButtonSegment(value: c, label: Text(courseShort(c))),
                    ],
                    selected: {_course},
                    onSelectionChanged: (s) => setState(() {
                      _course = s.first;
                      _courseChosen = true;
                    }),
                  ),
                ),
                ..._rows(all, _course),
                ...footer,
              ],
            );
          },
        );
      },
    );
  }

  /// Parent-entered times: a heading, one line each with an UNOFFICIAL
  /// tag, and (for parents) the "Add an unofficial time" button.
  List<Widget> _unofficialSection() {
    if (_unofficial.isEmpty && !_isParent) return const [];
    final canOpen = _isParent || _isCoach;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          'Unofficial times',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
        child: Text(
          _isCoach
              ? 'Typed in by a parent. They don\'t count for personal '
                    'bests, Team Rankings or the Hall of Fame until a coach '
                    'makes them official. Tap one to check it.'
              : 'Typed in by a parent. Only coaches can make a time '
                    'official; until then it doesn\'t count for personal '
                    'bests, Team Rankings or the Hall of Fame.',
        ),
      ),
      for (final r in _unofficial)
        ListTile(
          dense: true,
          visualDensity: const VisualDensity(vertical: -3),
          title: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${r.event.label} ${r.course.toUpperCase()} - '),
                TextSpan(
                  text: formatSwimTime(r.timeCs),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: UnofficialTag(),
                  ),
                ),
              ],
            ),
          ),
          subtitle: Text(
            '(${r.meetName} - ${formatDate(r.date)})'
            '${r.enteredByName == null || r.enteredByName!.isEmpty ? '' : '  ·  by ${r.enteredByName}'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: canOpen
              ? Icon(_isCoach ? Icons.fact_check_outlined : Icons.edit_outlined)
              : null,
          onTap: canOpen ? () => _openUnofficial(result: r) : null,
        ),
      if (_isParent)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: OutlinedButton.icon(
            onPressed: () => _openUnofficial(),
            icon: const Icon(Icons.add),
            label: const Text('Add an unofficial time'),
          ),
        ),
    ];
  }

  /// One row per event for [course]: "50 Free - 29.90" with the meet and
  /// date underneath.
  List<Widget> _rows(List<SwimResult> all, String course) {
    final bests = personalBests(all, course);
    final scheme = Theme.of(context).colorScheme;
    if (bests.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            _isCoach
                ? 'No ${course.toUpperCase()} times yet. '
                      'Tap Add a time to enter one.'
                : 'No ${course.toUpperCase()} times yet. Your '
                      'coach adds times after meets and time trials.',
          ),
        ),
      ];
    }
    return [
      for (final b in bests)
        ListTile(
          dense: true,
          visualDensity: const VisualDensity(vertical: -3),
          title: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${b.event.label} - '),
                TextSpan(
                  text: formatSwimTime(b.timeCs),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                if (isNewPb(b))
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'NEW',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          subtitle: Text(
            '(${b.meetName} - ${formatDateRange(b.date, b.endDate)})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openEvent(all, b.event, course),
        ),
    ];
  }
}

/// Every swim one swimmer has in one event and course, fastest first.
/// Coaches can tap a swim to change or delete it.
class _EventSwimsScreen extends StatefulWidget {
  const _EventSwimsScreen({
    required this.club,
    required this.swimmer,
    required this.course,
    required this.event,
    required this.swims,
  });
  final Membership club;
  final Swimmer swimmer;
  final String course;
  final SwimEvent event;
  final List<SwimResult> swims;

  @override
  State<_EventSwimsScreen> createState() => _EventSwimsScreenState();
}

class _EventSwimsScreenState extends State<_EventSwimsScreen> {
  late List<SwimResult> _swims = widget.swims;
  bool _changed = false;

  Future<void> _reload() async {
    final rows = await db
        .from('swim_results')
        .select(swimResultColumns)
        .eq('swimmer_id', widget.swimmer.id)
        .eq('course', widget.course)
        .eq('stroke', widget.event.stroke)
        .eq('distance', widget.event.distance);
    if (!mounted) return;
    setState(() {
      _changed = true;
      _swims = swimsIn(
        [for (final r in rows) SwimResult.fromRow(r)],
        widget.course,
        widget.event,
      );
    });
  }

  Future<void> _open({SwimResult? result}) async {
    final changed = await openTimeForm(
      context,
      club: widget.club,
      swimmers: [widget.swimmer],
      result: result,
      course: widget.course,
      event: widget.event,
    );
    if (changed) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isCoach = widget.club.isCoach;
    final title =
        '${widget.event.label} ${widget.course.toUpperCase()}  ·  '
        '${widget.swimmer.firstName}';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        floatingActionButton: isCoach
            ? FloatingActionButton.extended(
                onPressed: () => _open(),
                icon: const Icon(Icons.add),
                label: const Text('Add a time'),
              )
            : null,
        body: ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            if (_swims.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No times in this event any more.'),
              ),
            if (_swims.isNotEmpty)
              Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: TimesChart(swims: _swims),
                ),
              ),
            if (_swims.isNotEmpty) const Divider(height: 24),
            for (final (i, r) in _swims.indexed)
              ListTile(
                leading: i == 0
                    ? const Icon(Icons.emoji_events_outlined)
                    : const SizedBox(width: 24),
                title: Text(
                  formatSwimTime(r.timeCs) +
                      (i == 0
                          ? '  (PB)'
                          : '  ${formatTimeDiff(r.timeCs - _swims.first.timeCs)}'),
                ),
                subtitle: Text(
                  '(${r.meetName} - ${formatDateRange(r.date, r.endDate)})',
                ),
                trailing: isCoach ? const Icon(Icons.edit_outlined) : null,
                onTap: isCoach ? () => _open(result: r) : null,
              ),
          ],
        ),
      ),
    );
  }
}
