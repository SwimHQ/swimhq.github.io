import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/race_pace_screen.dart';
import '../screens/time_form.dart';
import '../time_standards.dart';
import 'common.dart';
import 'times_chart.dart';

/// One swimmer's personal bests, with an LCM / SCM toggle: one line per
/// event with the best time, its meet and date, and a NEW tag for PBs from
/// the last 30 days. Tap an event to see every swim in it.
/// Coaches (when [club] is a coach membership) also get "Add a time",
/// and can tap a swim to fix or delete it.
///
/// Below the bests: unofficial times typed in by a parent. Only coaches,
/// the swimmer and their parents see these. Parents get "Add an
/// unofficial time" and can fix their own; coaches can make one official.
class SwimmerBests extends StatefulWidget {
  const SwimmerBests({
    super.key,
    required this.swimmer,
    required this.club,
    this.title,
    this.titlePadding = const EdgeInsets.fromLTRB(16, 8, 16, 0),
  });
  final Swimmer swimmer;
  final Membership club;

  /// The heading ("Personal bests"); the Race pace button sits beside it.
  final String? title;
  final EdgeInsets titlePadding;

  @override
  State<SwimmerBests> createState() => _SwimmerBestsState();
}

class _SwimmerBestsState extends State<SwimmerBests> {
  late Future<List<SwimResult>> _results = _load();

  /// Parent-entered times, newest first (empty for teammates).
  List<SwimResult> _unofficial = const [];

  /// The club's time standards, with the cuts for this swimmer's gender
  /// and ages (empty when the club has none, or before the SQL is run).
  List<SwimmerStandard> _standards = const [];
  String _course = 'lcm';
  bool _courseChosen = false;

  bool get _isCoach => widget.club.isCoach;
  bool get _isParent => widget.club.role == 'parent';
  bool get _isSwimmer => widget.club.role == 'swimmer';

  /// The swimmer's race pace table (coaches and the swimmer).
  void _openRacePace(List<SwimResult> all) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RacePaceScreen(
          swimmer: widget.swimmer,
          results: all,
          course: _course,
        ),
      ),
    );
  }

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
    try {
      _standards = SwimmerStandard.fromRows(
        await rpcAllRows(
          'swimmer_standard_cuts',
          params: {'p_swimmer_id': widget.swimmer.id},
        ),
        widget.swimmer.gender,
      );
    } catch (_) {
      // Standards are extra: best times still show without them.
      _standards = const [];
    }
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

  /// The heading, with the Race pace button beside it for coaches and
  /// the swimmer once there are times.
  Widget _heading(List<SwimResult>? all) {
    final canPace = (_isCoach || _isSwimmer) && (all?.isNotEmpty ?? false);
    return Padding(
      padding: widget.titlePadding,
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(widget.title!, style: Theme.of(context).textTheme.titleMedium),
          if (canPace)
            OutlinedButton.icon(
              onPressed: () => _openRacePace(all!),
              icon: const Icon(Icons.speed),
              label: const Text('Race pace'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SwimResult>>(
      future: _results,
      builder: (context, snapshot) {
        final all = snapshot.data;
        final body = _body(all, snapshot.error);
        if (widget.title == null) return body;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [_heading(all), body],
        );
      },
    );
  }

  Widget _body(List<SwimResult>? all, Object? error) {
    if (all == null) {
      return LoadState(error: error, onRetry: _refresh);
    }
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._table(all),
            if (all.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  'NEW = best time set in the last 30 days. '
                  'Tap a time to see every swim in that event.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ..._standardGaps(all),
            if (_isCoach ||
                (_isSwimmer && all.isNotEmpty && widget.title == null))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_isCoach)
                      FilledButton.tonalIcon(
                        onPressed: _add,
                        icon: const Icon(Icons.add),
                        label: const Text('Add a time'),
                      ),
                    if (all.isNotEmpty && widget.title == null)
                      OutlinedButton.icon(
                        onPressed: () => _openRacePace(all),
                        icon: const Icon(Icons.speed),
                        label: const Text('Race pace'),
                      ),
                  ],
                ),
              ),
            ..._unofficialSection(),
          ],
        ),
      ),
    );
  }

  /// A line for each standard that has no times for the swimmer's age
  /// in some of their best times (e.g. a PDF with no age 12 table), so
  /// the missing letters don't look like a fault.
  List<Widget> _standardGaps(List<SwimResult> all) {
    final out = <Widget>[];
    final rows = bestsTable(all);
    for (final st in _standards) {
      final dates = [
        for (final (_, lcm, scm) in rows)
          if ((st.course == 'lcm' ? lcm : scm) case final r?) r.date,
      ];
      final ages = agesWithoutCuts(st, widget.swimmer.birthDate, dates);
      if (ages.isEmpty) continue;
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            '${st.name} (${courseShort(st.course)}) has no times for age '
            '${ages.join(', ')}, so ${ages.length == 1 ? 'that age gets' : 'those ages get'} '
            'no level.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }
    return out;
  }

  /// Parent-entered times: a heading, one line each with an UNOFFICIAL
  /// tag, and (for parents) the "Add an unofficial time" button.
  List<Widget> _unofficialSection() {
    if (_unofficial.isEmpty && !_isParent) return const [];
    final canOpen = _isParent || _isCoach;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Unofficial times',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (!_isCoach)
              const HelpLink(
                label: 'What is this?',
                title: 'Unofficial times',
                message:
                    'Typed in by a parent. Only coaches can make a time '
                    'official; until then it doesn\'t count for personal '
                    'bests, Team Rankings or the Hall of Fame.',
              ),
          ],
        ),
      ),
      if (_isCoach)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Text(
            'Typed in by a parent. They don\'t count for personal '
            'bests, Team Rankings or the Hall of Fame until a coach '
            'makes them official. Tap one to check it.',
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
            '(${tidyMeetName(r.meetName)} - ${formatDate(r.date)})'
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

  /// One table: Event | LCM | SCM, one row per event. Each time has the
  /// meet and date under it; "–" where there's no time. Tap a time to
  /// see every swim in that event and course.
  List<Widget> _table(List<SwimResult> all) {
    final rows = bestsTable(all);
    if (rows.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            _isCoach
                ? 'No times yet. Tap Add a time to enter one.'
                : 'No times yet. Your coach adds times after meets and '
                      'time trials.',
          ),
        ),
      ];
    }
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    Widget row(List<Widget> cells) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wide enough for "100 Breast" on one line.
          SizedBox(width: 98, child: cells[0]),
          Expanded(child: cells[1]),
          const SizedBox(width: 8),
          Expanded(child: cells[2]),
        ],
      ),
    );
    return [
      const SizedBox(height: 8),
      row([
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Event', style: head),
        ),
        for (final c in courses)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(courseShort(c), style: head),
          ),
      ]),
      const Divider(height: 1),
      for (final (event, lcm, scm) in rows) ...[
        row([
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            child: Text(
              event.label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          _cell(all, event, 'lcm', lcm),
          _cell(all, event, 'scm', scm),
        ]),
        const Divider(height: 1),
      ],
    ];
  }

  /// One time in the table: bold time (with NEW), meet and date under it,
  /// then the time standard level it reaches and what the next needs.
  Widget _cell(
    List<SwimResult> all,
    SwimEvent event,
    String course,
    SwimResult? best,
  ) {
    if (best == null) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(8, 10, 8, 10),
        child: Text('–'),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _openEvent(all, event, course),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: formatSwimTime(best.timeCs),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (isNewPb(best))
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'NEW',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SwumAt(result: best),
            for (final m in marksForTime(
              _standards,
              course,
              event,
              widget.swimmer.birthDate,
              best.date,
              best.timeCs,
            ))
              StandardMarkLine(
                mark: m,
                showName:
                    _standards.where((s) => s.course == course).length > 1,
              ),
          ],
        ),
      ),
    );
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
        appBar: AppBar(actions: const [TopBarEnd()], title: Text(title)),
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
                  '(${tidyMeetName(r.meetName)} - ${formatDateRange(r.date, r.endDate)})',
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

/// Where and when a best time was swum. The date has its own line, so a
/// long meet name can't push it out of sight on a phone.
class SwumAt extends StatelessWidget {
  const SwumAt({super.key, required this.result});
  final SwimResult result;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final meet = tidyMeetName(result.meetName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (meet.isNotEmpty)
          Text(
            meet,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
        Text(formatDateRange(result.date, result.endDate), style: small),
      ],
    );
  }
}

/// One standard under a best time: a level badge ("AA") and the time
/// needed for the next level: "Next A: 25.80 (drop 0.42)".
class StandardMarkLine extends StatelessWidget {
  const StandardMarkLine({
    super.key,
    required this.mark,
    this.showName = false,
  });
  final StandardMark mark;

  /// Shows the standard's name too, when the course has more than one.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    final level = mark.level;
    final next = mark.nextLevel;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (showName) Text(mark.standardName, style: small),
          if (level != null)
            Tooltip(
              message: mark.standardName,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  level,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          if (next != null)
            Text(
              'Next $next: ${formatSwimTime(mark.nextTimeCs!)} '
              '(drop ${formatSwimTime(mark.dropCs!)})',
              style: small,
            )
          else
            Text('Top level', style: small),
        ],
      ),
    );
  }
}
