import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../settings/settings_button.dart';
import '../club_schools.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import '../widgets/tied_places.dart';

/// Hall of Fame: the club's fastest times ever. For each event an
/// all-time top 3 and a top 3 for each single age (age on Dec 31 of the
/// year of the swim), girls and boys apart, plus relay records.
/// Everyone in the club sees them: coaches, swimmers and parents. When
/// the club is part of a school, they can also switch to the whole
/// school's Hall of Fame.
class TeamRecordsScreen extends StatefulWidget {
  const TeamRecordsScreen({
    super.key,
    required this.club,
    this.relays = false,
    this.schoolId,
    this.gender = 'female',
  });
  final Membership club;

  /// Set to show the Hall of Fame of a whole school instead (all its
  /// clubs together). [club] then only gives the title; nothing can be
  /// edited.
  final String? schoolId;

  /// Open on the relays instead of the individual events.
  final bool relays;

  /// Open on this gender: a swimmer's own, or a parent's child's.
  final String gender;

  @override
  State<TeamRecordsScreen> createState() => _TeamRecordsScreenState();
}

class _Records {
  _Records(this.individual, this.relays, [this.ages, this.categoryRelays]);
  final List<TeamRecord> individual;
  final List<RelayRecord> relays;

  /// Club view: the top 3 relays in each age category (12 & Under,
  /// 13 & Over). Null until the relay categories SQL step has been run.
  final List<RelayRecord>? categoryRelays;

  /// School view only: the ages with records, for the Age picker (the
  /// school's records come one course and age at a time).
  final List<int>? ages;
}

class _TeamRecordsScreenState extends State<TeamRecordsScreen> {
  late Future<_Records> _records = _load();

  /// The last records shown, kept on screen while the next ones load.
  _Records? _last;

  /// The organizations this club is in, if any, so members can switch to
  /// a whole organization's Hall of Fame.
  List<ClubSchool> _clubSchools = const [];

  /// The one shown while [_wholeSchool] is on.
  ClubSchool? _clubSchool;

  /// The one event to show, e.g. "50 Free".
  String _event = '50 Free';
  late bool _wholeSchool = widget.schoolId != null;
  String? get _schoolId => widget.schoolId ?? _clubSchool?.id;
  late bool _relays = widget.relays;
  late String _gender = widget.gender;
  int? _age; // null = all-time
  String? _relayCategory; // '12U' or '13O'; null = all relays
  String _course = 'lcm'; // phones only; wide screens show both

  Future<_Records> _load() async {
    final school = _wholeSchool ? _schoolId : null;
    if (school != null) {
      try {
        return await _loadSchool(school);
      } on PostgrestException {
        // The faster school Hall of Fame SQL step hasn't been run yet:
        // fall back to loading everything below.
      }
    }
    final results = await Future.wait(
      school != null
          ? [
              rpcAllRows(
                'school_team_records',
                params: {'p_school_id': school},
              ),
              rpcAllRows(
                'school_team_relay_records',
                params: {'p_school_id': school},
              ),
            ]
          : [
              rpcAllRows(
                'team_records',
                params: {'p_club_id': widget.club.clubId},
              ),
              rpcAllRows(
                'team_relay_records',
                params: {'p_club_id': widget.club.clubId},
              ),
            ],
    );
    List<RelayRecord>? categoryRelays;
    if (school == null) {
      try {
        categoryRelays = [
          for (final r in await rpcAllRows(
            'team_relay_category_records',
            params: {'p_club_id': widget.club.clubId},
          ))
            RelayRecord.fromRow(r),
        ];
      } on PostgrestException {
        // The relay categories SQL step hasn't been run yet: no picker.
      }
    }
    return _Records(
      [for (final r in results[0]) TeamRecord.fromRow(r)],
      [for (final r in results[1]) RelayRecord.fromRow(r)],
      null,
      categoryRelays,
    );
  }

  void _reload() => setState(() => _records = _load());

  /// The school's records for just the course and age on screen, so the
  /// database only works out (and sends) what is shown.
  Future<_Records> _loadSchool(String school) async {
    final results = await Future.wait([
      rpcAllRows(
        'school_hall_of_fame',
        params: {'p_school_id': school, 'p_course': _course, 'p_age': _age},
      ),
      rpcAllRows('school_team_relay_records', params: {'p_school_id': school}),
      rpcAllRows('school_record_ages', params: {'p_school_id': school}),
    ]);
    return _Records(
      [for (final r in results[0]) TeamRecord.fromRow(r)],
      [for (final r in results[1]) RelayRecord.fromRow(r)],
      {for (final r in results[2]) (r['age'] as num).toInt()}.toList()..sort(),
    );
  }

  /// School view: a new course or age means asking the database again.
  void _reloadSchool() {
    if (_wholeSchool) _records = _load();
  }

  @override
  void initState() {
    super.initState();
    // An extra organization's admin can only open this club's records.
    if (widget.schoolId == null && !widget.club.isViewer) _findSchool();
  }

  Future<void> _findSchool() async {
    try {
      final schools = await loadClubSchools(widget.club.clubId);
      if (mounted) setState(() => _clubSchools = schools);
    } catch (_) {
      // No school switch then; the club's own Hall of Fame still shows.
    }
  }

  /// Shows [school]'s Hall of Fame, or the club's own when null.
  void _showSchool(ClubSchool? school) => setState(() {
    _wholeSchool = school != null;
    _clubSchool = school;
    _records = _load();
  });

  /// Coaches can fix a relay's stroke, but not from the school view.
  bool get _canEdit => widget.club.isCoach && !_wholeSchool;

  /// The head coach (and school admins) can delete a wrong record.
  bool get _canDelete => widget.club.isHeadCoach && !_wholeSchool;

  /// Screens at least this wide show LCM and SCM side by side.
  static const _twoTablesWidth = 760.0;
  static const _compact = VisualDensity(horizontal: -2, vertical: -3);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text(
          widget.schoolId == null
              ? (_wholeSchool
                    ? '${_clubSchool?.name}: Hall of Fame'
                    : '${widget.club.clubName} Hall of Fame')
              : '${widget.club.clubName}: Hall of Fame',
        ),
      ),
      body: FutureBuilder<_Records>(
        future: _records,
        builder: (context, snapshot) {
          if (snapshot.hasData) _last = snapshot.data;
          final data = snapshot.data ?? (snapshot.hasError ? null : _last);
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          final ages =
              data.ages ??
              (_wholeSchool
                  ? ({
                      ...recordAges(data.individual, 'female'),
                      ...recordAges(data.individual, 'male'),
                    }.toList()..sort())
                  : recordAges(data.individual, _gender));
          if (_age != null && !ages.contains(_age)) _age = null;
          final events = hallOfFameEvents(
            data.individual,
            data.relays,
            relays: _relays,
            // The school view shows one course at a time.
            course: _wholeSchool ? _course : null,
          );
          if (events.isNotEmpty && !events.contains(_event)) {
            _event = events.contains('50 Free') ? '50 Free' : events.first;
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= _twoTablesWidth;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _filters(
                      ages,
                      events,
                      wide: wide,
                      categories: data.categoryRelays != null,
                    ),
                    if (_wholeSchool)
                      ..._schoolTables(data, wide)
                    else if (wide)
                      Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1100),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final c in courses)
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          12,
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
                                      ..._table(data, c, _gender),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: SegmentedButton<String>(
                          style: const ButtonStyle(visualDensity: _compact),
                          showSelectedIcon: false,
                          segments: [
                            for (final c in courses)
                              ButtonSegment(
                                value: c,
                                label: Text(courseShort(c)),
                              ),
                          ],
                          selected: {_course},
                          onSelectionChanged: (s) =>
                              setState(() => _course = s.first),
                        ),
                      ),
                      ..._table(data, _course, _gender),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Text(
                        _wholeSchool
                            ? 'Top 10 in each event across the school\'s '
                                  'clubs. Ages are as of Dec 31 of the year '
                                  'the time was swum; Open is all ages. '
                                  'Tied times share a place.'
                            : _relays
                            ? 'Relays swum for the club. Tied times share '
                                  'a place.${_canDelete
                                      ? ' Tap a relay to fix its stroke or delete it.'
                                      : _canEdit
                                      ? ' Coaches: tap a relay to fix its stroke if the results named it wrongly.'
                                      : ''}'
                            : 'Each swimmer\'s best time, swum while in '
                                  'the club. Ages are as of Dec 31 of the '
                                  'year the time was swum. Tied times '
                                  'share a place.${_canDelete ? ' Tap a time to delete it if it is wrong.' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Whole school: girls and boys side by side on wide screens (plus
  /// mixed relays), or one at a time on phones.
  List<Widget> _schoolTables(_Records data, bool wide) {
    final genders = [
      ('female', 'Girls'),
      ('male', 'Boys'),
      if (_relays &&
          data.relays.any((r) => r.gender == 'mixed' && r.course == _course))
        ('mixed', 'Mixed'),
    ];
    if (!genders.any((g) => g.$1 == _gender)) _gender = 'female';
    if (!wide) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton<String>(
            style: const ButtonStyle(visualDensity: _compact),
            showSelectedIcon: false,
            segments: [
              for (final (value, label) in genders)
                ButtonSegment(value: value, label: Text(label)),
            ],
            selected: {_gender},
            onSelectionChanged: (s) => setState(() => _gender = s.first),
          ),
        ),
        ..._table(data, _course, _gender),
      ];
    }
    return [
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560.0 * genders.length),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (value, label) in genders)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          label,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const Divider(height: 1),
                      ..._table(data, _course, value),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _filters(
    List<int> ages,
    List<String> events, {
    required bool wide,
    bool categories = false,
  }) {
    final genders = [
      ('female', 'Female'),
      ('male', 'Male'),
      if (_relays) ('mixed', 'Mixed'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (_clubSchools.length > 1)
            DropdownMenu<String>(
              label: const Text('Show'),
              initialSelection: _clubSchool?.id ?? '',
              requestFocusOnTap: false,
              dropdownMenuEntries: [
                const DropdownMenuEntry(value: '', label: 'This club'),
                for (final s in _clubSchools)
                  DropdownMenuEntry(value: s.id, label: s.name),
              ],
              onSelected: (id) => _showSchool(
                _clubSchools.where((s) => s.id == id).firstOrNull,
              ),
            ),
          if (_clubSchools.length == 1)
            SegmentedButton<bool>(
              style: const ButtonStyle(visualDensity: _compact),
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: false, label: Text('This club')),
                ButtonSegment(
                  value: true,
                  label: Text(_clubSchools.first.shortName ?? 'Whole school'),
                ),
              ],
              selected: {_wholeSchool},
              onSelectionChanged: (s) =>
                  _showSchool(s.first ? _clubSchools.first : null),
            ),
          SegmentedButton<bool>(
            style: const ButtonStyle(visualDensity: _compact),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Individual')),
              ButtonSegment(value: true, label: Text('Relays')),
            ],
            selected: {_relays},
            onSelectionChanged: (s) => setState(() {
              _relays = s.first;
              if (!_relays && _gender == 'mixed') _gender = 'female';
            }),
          ),
          if (_wholeSchool)
            SegmentedButton<String>(
              style: const ButtonStyle(visualDensity: _compact),
              showSelectedIcon: false,
              segments: [
                for (final c in courses)
                  ButtonSegment(value: c, label: Text(courseShort(c))),
              ],
              selected: {_course},
              onSelectionChanged: (s) => setState(() {
                _course = s.first;
                _reloadSchool();
              }),
            )
          else
            SegmentedButton<String>(
              style: const ButtonStyle(visualDensity: _compact),
              showSelectedIcon: false,
              segments: [
                for (final (value, label) in genders)
                  ButtonSegment(value: value, label: Text(label)),
              ],
              selected: {_gender},
              onSelectionChanged: (s) => setState(() => _gender = s.first),
            ),
          if (events.isNotEmpty)
            DropdownMenu<String>(
              key: ValueKey('event-$_relays-$_event-${events.join(',')}'),
              width: _relays ? 240 : 170,
              // Pick from the list only: typing in it left half-typed
              // names like "Breast Relay" showing.
              requestFocusOnTap: false,
              label: const Text('Event'),
              initialSelection: _event,
              dropdownMenuEntries: [
                for (final e in events) DropdownMenuEntry(value: e, label: e),
              ],
              onSelected: (v) => setState(() => _event = v ?? _event),
            ),
          if (_relays && categories && !_wholeSchool)
            DropdownMenu<String?>(
              key: ValueKey('category-$_relayCategory'),
              width: 160,
              requestFocusOnTap: false,
              label: const Text('Age'),
              initialSelection: _relayCategory,
              dropdownMenuEntries: [
                const DropdownMenuEntry(value: null, label: 'All-time'),
                for (final (value, label) in relayCategories)
                  DropdownMenuEntry(value: value, label: label),
              ],
              onSelected: (v) => setState(() => _relayCategory = v),
            ),
          if (!_relays)
            DropdownMenu<int?>(
              key: ValueKey('age-$_wholeSchool-$_gender-${ages.join(',')}'),
              width: 150,
              label: const Text('Age'),
              initialSelection: _age,
              dropdownMenuEntries: [
                DropdownMenuEntry(
                  value: null,
                  label: _wholeSchool ? 'Open' : 'All-time',
                ),
                for (final a in ages)
                  DropdownMenuEntry(value: a, label: 'Age $a'),
              ],
              onSelected: (v) => setState(() {
                _age = v;
                _reloadSchool();
              }),
            ),
        ],
      ),
    );
  }

  /// Coaches: change a relay's stroke or gender, for when the meet's
  /// results named it wrongly.
  Future<void> _fixRelay(RelayRecord r) async {
    var stroke = relayStroke(r.stroke);
    var gender = r.gender;
    // Relays are only freestyle or medley.
    const strokes = [('free', 'Freestyle'), ('medley', 'Medley')];
    const genders = [
      ('female', 'Female'),
      ('male', 'Male'),
      ('mixed', 'Mixed'),
    ];
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Fix this relay'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${r.label}, ${formatSwimTime(r.timeCs)} at ${tidyMeetName(r.meetName)}. '
                'Change it if the results named it wrongly.',
              ),
              const SizedBox(height: 16),
              const Text('Stroke'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final (value, label) in strokes)
                    ChoiceChip(
                      label: Text(label),
                      selected: stroke == value,
                      onSelected: (_) => setDialog(() => stroke = value),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Swum by'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final (value, label) in genders)
                    ChoiceChip(
                      label: Text(label),
                      selected: gender == value,
                      onSelected: (_) => setDialog(() => gender = value),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            if (_canDelete)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(context, 'delete'),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'delete') return _deleteRelay(r);
    if (choice != 'save') return;
    if (stroke == r.stroke && gender == r.gender) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'update_relay_type',
        params: {'p_relay_id': r.id, 'p_stroke': stroke, 'p_gender': gender},
      ),
      done: 'Relay updated.',
    );
    if (ok && mounted) {
      setState(() {
        _gender = gender;
        _records = _load();
      });
    }
  }

  /// Head coach: remove a relay swim that shouldn't be in Hall of Fame.
  Future<void> _deleteRelay(RelayRecord r) async {
    final sure = await confirm(
      context,
      title: 'Delete this relay?',
      message:
          '${r.label}, ${formatSwimTime(r.timeCs)} at '
          '${tidyMeetName(r.meetName)} will be removed from the app. '
          'This can\'t be undone.',
      yes: 'Delete',
    );
    if (!sure || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc('delete_relay_result', params: {'p_relay_id': r.id}),
      done: 'Relay deleted.',
    );
    if (ok && mounted) setState(() => _records = _load());
  }

  /// Head coach: remove a wrong individual time. It is the swimmer's
  /// real swim, so it also leaves their best times and Team Rankings.
  Future<void> _deleteSwim(TeamRecord r) async {
    final sure = await confirm(
      context,
      title: 'Delete this time?',
      message:
          '${r.swimmerName}: ${r.event.label} ${courseShort(r.course)}, '
          '${formatSwimTime(r.timeCs)} at ${tidyMeetName(r.meetName)}.\n\n'
          'The time will be removed from the app, so it also leaves '
          '${r.swimmerName}\'s best times and Team Rankings. '
          'This can\'t be undone.',
      yes: 'Delete',
    );
    if (!sure || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'delete_record_swim',
        params: {
          'p_swimmer_id': r.swimmerId,
          'p_course': r.course,
          'p_stroke': r.event.stroke,
          'p_distance': r.event.distance,
          'p_time_cs': r.timeCs,
          'p_swim_date': dbDate(r.date),
        },
      ),
      done: 'Time deleted.',
    );
    if (ok && mounted) setState(() => _records = _load());
  }

  /// The records of one course: a heading per event, then its top 3.
  List<Widget> _table(_Records data, String course, String gender) {
    final theme = Theme.of(context);
    Widget eventTitle(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    Widget empty() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text('No ${course.toUpperCase()} records here yet.'),
    );

    if (_relays) {
      final category = _wholeSchool ? null : _relayCategory;
      final groups = relaysByEvent(
        category == null || data.categoryRelays == null
            ? data.relays
            : data.categoryRelays!.where((r) => r.category == category),
        course: course,
        gender: gender,
      ).where((g) => g.$1 == _event).toList();
      if (groups.isEmpty) return [empty()];
      return [
        for (final (label, relays) in groups) ...[
          eventTitle(label),
          ...tiedPlaceTiles(wrapTitle: true, [
            for (final r in relays)
              _wholeSchool
                  ? PlaceEntry(
                      place: r.place,
                      timeCs: r.timeCs,
                      title: r.team.isEmpty ? 'Relay team' : r.team,
                      detail: r.swimmers.join(', '),
                      meet: r.meetName,
                      date: r.date,
                      endDate: r.endDate,
                    )
                  : PlaceEntry(
                      place: r.place,
                      timeCs: r.timeCs,
                      title: r.swimmers.isEmpty
                          ? 'Relay team'
                          : r.swimmers.join(', '),
                      meet: r.meetName,
                      date: r.date,
                      endDate: r.endDate,
                      onTap: _canEdit && r.id.isNotEmpty
                          ? () => _fixRelay(r)
                          : null,
                    ),
          ]),
        ],
      ];
    }

    final groups = recordsByEvent(
      data.individual,
      course: course,
      gender: gender,
      age: _age,
    ).where((g) => g.$1.label == _event).toList();
    if (groups.isEmpty) return [empty()];
    String title(TeamRecord r) {
      if (!_wholeSchool) return r.swimmerName;
      final (name, club) = splitClubName(r.swimmerName);
      return club.isEmpty ? name : '$name - $club';
    }

    return [
      for (final (event, records) in groups) ...[
        eventTitle(event.label),
        ...tiedPlaceTiles([
          for (final r in records)
            PlaceEntry(
              place: r.place,
              timeCs: r.timeCs,
              title: title(r),
              meet: r.meetName,
              date: r.date,
              endDate: r.endDate,
              onTap: _canDelete && r.swimmerId.isNotEmpty
                  ? () => _deleteSwim(r)
                  : null,
              icon: Icons.delete_outline,
            ),
        ]),
      ],
    ];
  }
}
