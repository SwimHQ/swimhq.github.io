import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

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
  });
  final Membership club;

  /// Set to show the Hall of Fame of a whole school instead (all its
  /// clubs together). [club] then only gives the title; nothing can be
  /// edited.
  final String? schoolId;

  /// Open on the relays instead of the individual events.
  final bool relays;

  @override
  State<TeamRecordsScreen> createState() => _TeamRecordsScreenState();
}

class _Records {
  _Records(this.individual, this.relays);
  final List<TeamRecord> individual;
  final List<RelayRecord> relays;
}

class _TeamRecordsScreenState extends State<TeamRecordsScreen> {
  late Future<_Records> _records = _load();

  /// The school this club belongs to, if any, so members can switch to
  /// the whole school's Hall of Fame.
  String? _clubSchoolId;
  String? _clubSchoolName;
  String? _clubSchoolShort;

  /// The one event to show, e.g. "50 Free".
  String _event = '50 Free';
  late bool _wholeSchool = widget.schoolId != null;
  String? get _schoolId => widget.schoolId ?? _clubSchoolId;
  late bool _relays = widget.relays;
  String _gender = 'female';
  int? _age; // null = all-time
  String _course = 'lcm'; // phones only; wide screens show both

  Future<_Records> _load() async {
    final school = _wholeSchool ? _schoolId : null;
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
    return _Records(
      [for (final r in results[0]) TeamRecord.fromRow(r)],
      [for (final r in results[1]) RelayRecord.fromRow(r)],
    );
  }

  void _reload() => setState(() => _records = _load());

  @override
  void initState() {
    super.initState();
    if (widget.schoolId == null) _findSchool();
  }

  Future<void> _findSchool() async {
    try {
      Future<Map<String, dynamic>?> read(String school) => db
          .from('clubs')
          .select('school_id, schools($school)')
          .eq('id', widget.club.clubId)
          .maybeSingle();
      Map<String, dynamic>? row;
      try {
        row = await read('name, short_name');
      } catch (_) {
        row = await read('name'); // the short name update isn't run yet
      }
      final id = row?['school_id'] as String?;
      final name = row?['schools']?['name'] as String?;
      if (id == null || name == null || !mounted) return;
      final short = (row?['schools']?['short_name'] as String?)?.trim();
      setState(() {
        _clubSchoolId = id;
        _clubSchoolName = name;
        _clubSchoolShort = short == null || short.isEmpty
            ? null
            : short.toUpperCase();
      });
    } catch (_) {
      // No school switch then; the club's own Hall of Fame still shows.
    }
  }

  void _showWholeSchool(bool on) => setState(() {
    _wholeSchool = on;
    _records = _load();
  });

  /// Coaches can fix a relay's stroke, but not from the school view.
  bool get _canEdit => widget.club.isCoach && !_wholeSchool;

  /// Screens at least this wide show LCM and SCM side by side.
  static const _twoTablesWidth = 760.0;
  static const _compact = VisualDensity(horizontal: -2, vertical: -3);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.schoolId == null
              ? (_wholeSchool
                    ? '$_clubSchoolName: Hall of Fame'
                    : '${widget.club.clubName} Hall of Fame')
              : '${widget.club.clubName}: Hall of Fame',
        ),
      ),
      body: FutureBuilder<_Records>(
        future: _records,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          final ages = _wholeSchool
              ? ({
                  ...recordAges(data.individual, 'female'),
                  ...recordAges(data.individual, 'male'),
                }.toList()..sort())
              : recordAges(data.individual, _gender);
          if (_age != null && !ages.contains(_age)) _age = null;
          final events = hallOfFameEvents(
            data.individual,
            data.relays,
            relays: _relays,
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
                    _filters(ages, events, wide: wide),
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
                                  'a place.${_canEdit ? ' Coaches: tap a relay to fix its stroke if the results named it wrongly.' : ''}'
                            : 'Each swimmer\'s best time, swum while in '
                                  'the club. Ages are as of Dec 31 of the '
                                  'year the time was swum. Tied times '
                                  'share a place.',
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

  Widget _filters(List<int> ages, List<String> events, {required bool wide}) {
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
          if (widget.schoolId == null && _clubSchoolName != null)
            SegmentedButton<bool>(
              style: const ButtonStyle(visualDensity: _compact),
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: false, label: Text('This club')),
                ButtonSegment(
                  value: true,
                  label: Text(_clubSchoolShort ?? 'Whole school'),
                ),
              ],
              selected: {_wholeSchool},
              onSelectionChanged: (s) => _showWholeSchool(s.first),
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
              onSelectionChanged: (s) => setState(() => _course = s.first),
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
              width: 170,
              label: const Text('Event'),
              initialSelection: _event,
              dropdownMenuEntries: [
                for (final e in events) DropdownMenuEntry(value: e, label: e),
              ],
              onSelected: (v) => setState(() => _event = v ?? _event),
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
              onSelected: (v) => setState(() => _age = v),
            ),
        ],
      ),
    );
  }

  /// Coaches: change a relay's stroke or gender, for when the meet's
  /// results named it wrongly.
  Future<void> _fixRelay(RelayRecord r) async {
    var stroke = r.stroke;
    var gender = r.gender;
    const strokes = [
      ('free', 'Free'),
      ('medley', 'Medley'),
      ('back', 'Back'),
      ('breast', 'Breast'),
      ('fly', 'Fly'),
    ];
    const genders = [
      ('female', 'Female'),
      ('male', 'Male'),
      ('mixed', 'Mixed'),
    ];
    final save = await showDialog<bool>(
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
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (save != true || !mounted) return;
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
      final groups = relaysByEvent(
        data.relays,
        course: course,
        gender: gender,
      ).where((g) => g.$1 == _event).toList();
      if (groups.isEmpty) return [empty()];
      if (_wholeSchool) {
        return [
          for (final (label, relays) in groups) ...[
            eventTitle(label),
            for (final r in relays)
              _schoolLine(
                place: r.place,
                time: r.timeCs,
                name: r.team.isEmpty ? 'Relay team' : r.team,
                club: '',
                swimmers: r.swimmers.join(', '),
                meet: r.meetName,
                date: r.date,
                endDate: r.endDate,
              ),
          ],
        ];
      }
      return [
        for (final (label, relays) in groups) ...[
          eventTitle(label),
          for (final r in relays)
            _line(
              place: r.place,
              time: r.timeCs,
              name: r.swimmers.isEmpty ? 'Relay team' : r.swimmers.join(', '),
              meet: r.meetName,
              date: r.date,
              endDate: r.endDate,
              wrapName: true,
              onTap: _canEdit && r.id.isNotEmpty ? () => _fixRelay(r) : null,
            ),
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
    if (_wholeSchool) {
      return [
        for (final (event, records) in groups) ...[
          eventTitle(event.label),
          for (final r in records)
            () {
              final (name, club) = splitClubName(r.swimmerName);
              return _schoolLine(
                place: r.place,
                time: r.timeCs,
                name: name,
                club: club,
                meet: r.meetName,
                date: r.date,
                endDate: r.endDate,
              );
            }(),
        ],
      ];
    }
    return [
      for (final (event, records) in groups) ...[
        eventTitle(event.label),
        for (final r in records)
          _line(
            place: r.place,
            time: r.timeCs,
            name: r.swimmerName,
            meet: r.meetName,
            date: r.date,
            endDate: r.endDate,
          ),
      ],
    ];
  }

  /// The place in a small circle. Same width for 1 and 10 so the names
  /// line up.
  Widget _placeBadge(int place) => SizedBox(
    width: 28,
    child: CircleAvatar(
      radius: 13,
      child: Text('$place', style: TextStyle(fontSize: place >= 10 ? 11 : 13)),
    ),
  );

  /// The time in its own column on the right, with digits of equal width
  /// so the times line up under each other.
  Widget _timeText(int time) => Text(
    formatSwimTime(time),
    textAlign: TextAlign.right,
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.bold,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );

  /// School view: "1  Ana Reyes - Club ........ 29.90" with
  /// "(Meet - Date)" underneath (and the relay swimmers above it).
  Widget _schoolLine({
    required int place,
    required int time,
    required String name,
    required String club,
    required String meet,
    required DateTime date,
    DateTime? endDate,
    String swimmers = '',
  }) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -3),
      leading: _placeBadge(place),
      minLeadingWidth: 28,
      title: Text(
        club.isEmpty ? name : '$name - $club',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (swimmers.isNotEmpty) swimmers,
          '(${tidyMeetName(meet)} - ${formatDateRange(date, endDate)})',
        ].join('\n'),
        maxLines: swimmers.isEmpty ? 1 : 3,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: _timeText(time),
    );
  }

  /// Club view: "1  Ana Reyes ........ 29.90" with "(Meet - Date)"
  /// underneath.
  Widget _line({
    required int place,
    required int time,
    required String name,
    required String meet,
    required DateTime date,
    DateTime? endDate,
    bool wrapName = false,
    VoidCallback? onTap,
  }) {
    return ListTile(
      onTap: onTap,
      dense: true,
      visualDensity: const VisualDensity(vertical: -3),
      leading: _placeBadge(place),
      minLeadingWidth: 28,
      title: Text(
        name,
        maxLines: wrapName ? 3 : 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '(${tidyMeetName(meet)} - ${formatDateRange(date, endDate)})',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _timeText(time),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            const Icon(Icons.edit_outlined, size: 18),
          ],
        ],
      ),
    );
  }
}
