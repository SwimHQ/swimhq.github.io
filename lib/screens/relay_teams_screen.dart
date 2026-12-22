import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../brand/brand_colors.dart';
import '../export/export.dart';
import '../logic.dart';
import '../models.dart';
import '../relay_teams.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';
import 'today_tab.dart' show loadOverview, openAttendance;

/// One day's training for the relay squad maker: the sessions, each
/// one's marks (session id -> swimmer id -> status), the marked swimmers
/// and their times.
typedef RelayDay = ({
  List<SessionOverview> sessions,
  Map<String, Map<String, String>> marks,
  List<Swimmer> swimmers,
  List<SwimResult> results,
});

/// "Relay squad maker" (from the coach's side menu). The coach ticks the
/// groups taking part and picks how many teams; the app forms fair teams
/// from the swimmers marked Present that day. The coach can then move or
/// swap swimmers, and print the teams. The teams are remembered on this
/// device for the day, so closing the page doesn't lose them.
class RelayTeamsScreen extends StatefulWidget {
  const RelayTeamsScreen({super.key, required this.club, this.loader});
  final Membership club;

  /// For tests: used instead of reading the database.
  final Future<RelayDay> Function(DateTime day)? loader;

  @override
  State<RelayTeamsScreen> createState() => _RelayTeamsScreenState();
}

class _RelayTeamsScreenState extends State<RelayTeamsScreen> {
  DateTime _day = dateOnly();
  RelayDay? _data;
  Object? _error;
  int _loadNr = 0;

  /// The ticked sessions: at most one per group.
  final Set<String> _picked = {};
  bool _late = false;
  RelayLeg _leg = relayLegChoices.first;

  /// The number of teams, or null to follow the number of swimmers.
  int? _count;
  int _seed = 0;

  /// The teams, as swimmer ids. Empty until "Make teams" is tapped.
  List<List<String>> _teams = [];

  @override
  void initState() {
    super.initState();
    _load(restore: true);
  }

  // ----- Reading -----

  Future<void> _load({bool restore = false}) async {
    final nr = ++_loadNr;
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final data = await (widget.loader ?? _fetch)(_day);
      final saved = restore ? await _readSaved() : null;
      if (!mounted || nr != _loadNr) return;
      setState(() {
        _data = data;
        if (saved != null) _restore(saved);
        _tidyPicked(data);
      });
    } catch (e) {
      if (mounted && nr == _loadNr) setState(() => _error = e);
    }
  }

  /// Unticks sessions that can't be used any more, and drops swimmers who
  /// are no longer present from the teams.
  void _tidyPicked(RelayDay data) {
    final usable = {
      for (final s in data.sessions)
        if (s.isMarked && !s.cancelled) s.sessionId,
    };
    _picked.removeWhere((id) => !usable.contains(id));
    final here = {for (final s in _pool) s.id};
    for (final t in _teams) {
      t.removeWhere((id) => !here.contains(id));
    }
    if (_teams.every((t) => t.isEmpty)) _teams = [];
  }

  Future<RelayDay> _fetch(DateTime day) async {
    final clubId = widget.club.clubId;
    final sessions = [
      for (final s in await loadOverview(clubId, day, day))
        if (!s.cancelled) s,
    ];
    final marks = <String, Map<String, String>>{};
    final marked = [
      for (final s in sessions)
        if (s.isMarked) s.sessionId,
    ];
    if (marked.isEmpty) {
      return (
        sessions: sessions,
        marks: marks,
        swimmers: <Swimmer>[],
        results: <SwimResult>[],
      );
    }
    final rows = await selectAllRows(
      () => db
          .from('attendance')
          .select('id, session_id, swimmer_id, status')
          .eq('club_id', clubId)
          .inFilter('session_id', marked)
          .order('id'),
    );
    final ids = <String>{};
    for (final r in rows) {
      final status = r['status'] as String;
      final swimmer = r['swimmer_id'] as String;
      (marks[r['session_id'] as String] ??= {})[swimmer] = status;
      if (status == 'present' || status == 'late') ids.add(swimmer);
    }
    // Asks about 80 swimmers at a time, so the request isn't too long.
    final all = ids.toList();
    final swimmers = <Swimmer>[];
    final results = <SwimResult>[];
    await Future.wait([
      for (var i = 0; i < all.length; i += 80) ...[
        selectAllRows(
          () => db
              .from('swimmers')
              .select(swimmerColumns)
              .inFilter('id', all.skip(i).take(80).toList())
              .order('id'),
        ).then((rows) => swimmers.addAll(rows.map(Swimmer.fromRow))),
        selectAllRows(
          () => db
              .from('swim_results')
              .select(swimResultColumns)
              .inFilter('swimmer_id', all.skip(i).take(80).toList())
              .inFilter('distance', [50, 100, 200])
              .neq('stroke', 'im')
              .order('id'),
        ).then((rows) => results.addAll(rows.map(SwimResult.fromRow))),
      ],
    ]);
    return (
      sessions: sessions,
      marks: marks,
      swimmers: swimmers,
      results: results,
    );
  }

  // ----- Remembering the teams on this device -----

  String get _savedKey => 'relay_teams_${widget.club.clubId}';

  Future<Map<String, dynamic>?> _readSaved() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(_savedKey);
      if (text == null) return null;
      final saved = jsonDecode(text) as Map<String, dynamic>;
      return saved['day'] == dbDate(_day) ? saved : null;
    } catch (_) {
      return null; // The teams just aren't remembered.
    }
  }

  void _restore(Map<String, dynamic> saved) {
    _picked.addAll(List<String>.from(saved['sessions'] as List));
    _late = saved['late'] == true;
    _leg = relayLegChoices[saved['leg'] as int];
    _teams = [
      for (final t in saved['teams'] as List) List<String>.from(t as List),
    ];
    _count = _teams.length;
    _edited = saved['edited'] == true;
  }

  Future<void> _remember() async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _savedKey,
        jsonEncode({
          'day': dbDate(_day),
          'sessions': _picked.toList(),
          'late': _late,
          'leg': relayLegChoices.indexOf(_leg),
          'teams': _teams,
          'edited': _edited,
        }),
      );
    } catch (_) {
      // Not remembering is fine; the teams are still on screen.
    }
  }

  // ----- Who can swim -----

  int _marked(SessionOverview s, String status) =>
      _data!.marks[s.sessionId]?.values.where((v) => v == status).length ?? 0;

  /// The swimmers who are here: Present (and Late, when switched on) in a
  /// ticked session, A-Z.
  List<Swimmer> get _pool {
    final here = {
      for (final id in _picked)
        for (final m in (_data!.marks[id] ?? const {}).entries)
          if (m.value == 'present' || (_late && m.value == 'late')) m.key,
    };
    return [
      for (final s in _data!.swimmers)
        if (here.contains(s.id)) s,
    ]..sort(compareSwimmers);
  }

  /// The training group each swimmer is here with: the ticked session they
  /// were marked in, else any other session that day.
  Map<String, RelayGroup> get _groups => {
    for (final ticked in [false, true])
      for (final s in _data!.sessions)
        if (_picked.contains(s.sessionId) == ticked)
          for (final m in (_data!.marks[s.sessionId] ?? const {}).entries)
            if (m.value == 'present' || m.value == 'late')
              m.key: (name: s.groupName, level: s.groupLevel),
  };

  int get _lateCount => {
    for (final id in _picked)
      for (final m in (_data!.marks[id] ?? const {}).entries)
        if (m.value == 'late') m.key,
  }.length;

  void _toggle(SessionOverview s, bool on) => setState(() {
    if (on) {
      // One session per group, so a morning swimmer who skipped the
      // afternoon isn't counted as here.
      for (final o in _data!.sessions) {
        if (o.groupId == s.groupId) _picked.remove(o.sessionId);
      }
      _picked.add(s.sessionId);
    } else {
      _picked.remove(s.sessionId);
    }
  });

  // ----- Teams -----

  void _make(List<Swimmer> pool, int count, {bool shuffle = false}) {
    if (shuffle) _seed++;
    final teams = makeRelayTeams(
      relaySwimmers(pool, _data!.results, _leg, groups: _groups, today: _day),
      count,
      seed: _seed,
    );
    setState(
      () => _teams = [
        for (final t in teams) [for (final s in t) s.id],
      ],
    );
    _remember();
  }

  Future<void> _makeNew(
    List<Swimmer> pool,
    int count, {
    bool shuffle = false,
  }) async {
    if (_edited) {
      final yes = await confirm(
        context,
        title: 'Make new teams?',
        message: 'The changes you made by hand will be lost.',
        yes: 'Make new teams',
      );
      if (!yes || !mounted) return;
    }
    _edited = false;
    _make(pool, count, shuffle: shuffle);
  }

  /// True once the coach moved someone by hand.
  bool _edited = false;

  /// Moves [id] to team [to], or off the teams when [to] is null. With
  /// [swapWith], that swimmer takes their place.
  void _move(String id, int? to, {String? swapWith}) {
    setState(() {
      final from = _teams.indexWhere((t) => t.contains(id));
      if (from >= 0) _teams[from].remove(id);
      if (to != null) {
        if (swapWith != null) {
          _teams[to].remove(swapWith);
          if (from >= 0) _teams[from].add(swapWith);
        }
        _teams[to].add(id);
      }
      _edited = true;
    });
    _remember();
  }

  Future<void> _tapSwimmer(
    RelaySwimmer s,
    List<List<RelaySwimmer>> teams,
  ) async {
    final from = teams.indexWhere((t) => t.any((x) => x.id == s.id));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final text = Theme.of(context).textTheme;
        void done(int? to, {String? swapWith}) {
          Navigator.pop(context);
          _move(s.id, to, swapWith: swapWith);
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.75,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(s.swimmer.fullName, style: text.titleMedium),
                  subtitle: Text(
                    from < 0 ? 'Not on a team' : 'On Team ${from + 1}',
                  ),
                ),
                if (from >= 0)
                  ListTile(
                    leading: const Icon(Icons.person_remove_outlined),
                    title: const Text('Take off the team'),
                    onTap: () => done(null),
                  ),
                for (final (i, t) in teams.indexed)
                  if (i != from) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.arrow_forward),
                      title: Text(
                        from < 0
                            ? 'Add to Team ${i + 1}'
                            : 'Move to Team ${i + 1}',
                      ),
                      subtitle: Text(relayTeamLine(t)),
                      onTap: () => done(i),
                    ),
                    if (from >= 0)
                      for (final o in t)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(
                            left: 56,
                            right: 16,
                          ),
                          leading: const Icon(Icons.swap_horiz),
                          title: Text('Swap with ${o.swimmer.fullName}'),
                          trailing: Text(relayLegTime(o)),
                          onTap: () => done(i, swapWith: o.id),
                        ),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _print(List<List<RelaySwimmer>> teams) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await printHtml(
        relayTeamsHtml(
          clubName: widget.club.clubName,
          day: _day,
          leg: _leg,
          teams: teams,
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not open printing. Please try again.'),
        ),
      );
    }
  }

  Future<void> _pickDay() async {
    final today = dateOnly();
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(today.year - 1, 1, 1),
      lastDate: today,
      helpText: 'Relay teams for which day?',
    );
    if (day == null || !mounted || dateOnly(day) == _day) return;
    _day = dateOnly(day);
    _picked.clear();
    _teams = [];
    _count = null;
    _edited = false;
    _load(restore: true);
  }

  // ----- Screen -----

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relay squad maker'),
        actions: const [TopBarEnd()],
      ),
      body: _data == null
          ? LoadState(error: _error, onRetry: () => _load(restore: true))
          : _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final data = _data!;
    final pool = _pool;
    final text = Theme.of(context).textTheme;
    final muted = TextStyle(color: BrandPalette.of(context).secondaryText);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        PageWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: const Icon(Icons.today),
                title: Text(
                  _day == dateOnly()
                      ? 'Today, ${formatDayShort(_day)}'
                      : formatDayShort(_day),
                ),
                trailing: TextButton(
                  onPressed: _pickDay,
                  child: const Text('Other day'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('1. Groups taking part', style: text.titleMedium),
              ),
              if (data.sessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('No training on this day.', style: muted),
                ),
              for (final s in data.sessions) _sessionTile(s),
              if (_lateCount > 0)
                SwitchListTile(
                  title: const Text('Include Late swimmers'),
                  subtitle: Text('$_lateCount marked Late'),
                  value: _late,
                  onChanged: (v) => setState(() => _late = v),
                ),
              if (_picked.isNotEmpty) ..._options(pool, text, muted),
            ],
          ),
        ),
        if (_teams.isNotEmpty) _teamsView(pool, text, muted),
      ],
    );
  }

  Widget _sessionTile(SessionOverview s) {
    final title = '${s.groupName}   ${timeRange(s.start, s.end)}';
    final badge = LevelBadge(level: s.groupLevel, colour: s.groupColour);
    if (!s.isMarked) {
      return ListTile(
        leading: badge,
        title: Text(title),
        subtitle: const Text('Attendance not taken yet'),
        trailing: OutlinedButton(
          onPressed: () async {
            if (await openAttendance(context, widget.club, s) && mounted) {
              _load();
            }
          },
          child: const Text('Take it'),
        ),
      );
    }
    return CheckboxListTile(
      secondary: badge,
      title: Text(title),
      subtitle: Text('${_marked(s, 'present')} present'),
      value: _picked.contains(s.sessionId),
      onChanged: (v) => _toggle(s, v ?? false),
    );
  }

  List<Widget> _options(List<Swimmer> pool, TextTheme text, TextStyle muted) {
    final n = pool.length;
    const inset = EdgeInsets.symmetric(horizontal: 16);
    if (n < 4) {
      return [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Only $n present. Relay teams need at least 4 swimmers.',
            style: muted,
          ),
        ),
      ];
    }
    final count = (_count ?? suggestedRelayTeams(n)).clamp(2, maxRelayTeams(n));
    final small = n ~/ count;
    final extra = n % count;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text('2. How many teams?', style: text.titleMedium),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Fewer teams',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: count > 2
                  ? () => setState(() => _count = count - 1)
                  : null,
            ),
            SizedBox(
              width: 36,
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: 'More teams',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: count < maxRelayTeams(n)
                  ? () => setState(() => _count = count + 1)
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                extra == 0
                    ? '$n swimmers, $small on each team'
                    : '$n swimmers: $extra ${extra == 1 ? 'team' : 'teams'} '
                          'of ${small + 1}, ${count - extra} of $small. On '
                          'the smaller teams, one swims twice.',
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Match teams by', style: text.titleMedium),
            DropdownButton<RelayLeg>(
              value: _leg,
              items: [
                for (final l in relayLegChoices)
                  DropdownMenuItem(value: l, child: Text(l.label)),
              ],
              onChanged: (l) => setState(() => _leg = l ?? _leg),
            ),
          ],
        ),
      ),
      Padding(
        padding: inset,
        child: Text(
          'Boys, girls, training groups and ages are spread evenly over the '
          'teams, then the teams are matched by best times.',
          style: muted,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: FilledButton.icon(
          onPressed: () => _makeNew(pool, count),
          icon: const Icon(Icons.groups),
          label: Text(_teams.isEmpty ? 'Make teams' : 'Make new teams'),
        ),
      ),
    ];
  }

  Widget _teamsView(List<Swimmer> pool, TextTheme text, TextStyle muted) {
    final onTeam = {for (final t in _teams) ...t};
    final everyone = relaySwimmers(
      // Swimmers stay on their team until new teams are made, even when
      // their group is unticked.
      {
        ...pool,
        for (final s in _data!.swimmers)
          if (onTeam.contains(s.id)) s,
      },
      _data!.results,
      _leg,
      groups: _groups,
      today: _day,
    );
    final byId = {for (final s in everyone) s.id: s};
    final teams = [
      for (final t in _teams) [for (final id in t) ?byId[id]],
    ];
    final spare = [
      for (final s in everyone)
        if (!onTeam.contains(s.id)) s,
    ];
    final lineups = relayLineups(teams);
    final totals = [
      for (final l in lineups)
        if (l.order.isNotEmpty) l.totalCs,
    ]..sort();
    final gap = totals.isEmpty ? 0 : totals.last - totals.first;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 24),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Teams', style: text.titleLarge),
                  OutlinedButton.icon(
                    onPressed: pool.length < 4
                        ? null
                        : () => _makeNew(
                            pool,
                            _teams.length.clamp(2, maxRelayTeams(pool.length)),
                            shuffle: true,
                          ),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Shuffle'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _print(teams),
                    icon: const Icon(Icons.print),
                    label: const Text('Print / PDF'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Fastest and slowest team are ${formatSwimTime(gap)} seconds '
                'apart on paper. Tap a swimmer to move or swap them. '
                '~ means estimated: no best time in that event yet.',
                style: muted,
              ),
              if (spare.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Not on a team', style: text.titleMedium),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in spare)
                      ActionChip(
                        avatar: const Icon(Icons.add),
                        label: Text(s.swimmer.fullName),
                        onPressed: () => _tapSwimmer(s, teams),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, box) {
                  final columns = (box.maxWidth / 320).floor().clamp(1, 3);
                  final width =
                      (box.maxWidth - 12 * (columns - 1)) / columns - 0.01;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (i, l) in lineups.indexed)
                        SizedBox(
                          width: width,
                          child: _teamCard(i, l, teams, text, muted),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamCard(
    int i,
    ({List<RelaySwimmer> order, int totalCs}) lineup,
    List<List<RelaySwimmer>> teams,
    TextTheme text,
    TextStyle muted,
  ) {
    const figures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    final seen = <String>{};
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Team ${i + 1}', style: text.titleMedium),
                  ),
                  Text(
                    formatSwimTime(lineup.totalCs),
                    style: text.titleMedium?.merge(figures),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                [
                  relayTeamLine(teams[i]),
                  if (relayGroupLine(teams[i]).isNotEmpty)
                    relayGroupLine(teams[i]),
                ].join('\n'),
                style: muted,
              ),
            ),
            for (final (n, s) in lineup.order.indexed)
              InkWell(
                onTap: () => _tapSwimmer(s, teams),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(width: 24, child: Text('${n + 1}')),
                      Expanded(
                        child: Text(
                          '${s.swimmer.fullName}, ${s.age}'
                          '${seen.add(s.id) ? '' : ' (again)'}',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(relayLegTime(s), style: figures),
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
