import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

/// Team Records: the club's fastest times ever. For each event an
/// all-time top 3 and a top 3 for each single age (age on Dec 31 of the
/// year of the swim), girls and boys apart, plus relay records.
/// Everyone in the club sees them: coaches, swimmers and parents.
class TeamRecordsScreen extends StatefulWidget {
  const TeamRecordsScreen({super.key, required this.club});
  final Membership club;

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
  bool _relays = false;
  String _gender = 'female';
  int? _age; // null = all-time
  String _course = 'lcm'; // phones only; wide screens show both

  Future<_Records> _load() async {
    final results = await Future.wait([
      db.rpc('team_records', params: {'p_club_id': widget.club.clubId}),
      db.rpc('team_relay_records', params: {'p_club_id': widget.club.clubId}),
    ]);
    return _Records(
      [for (final r in results[0] as List) TeamRecord.fromRow(r)],
      [for (final r in results[1] as List) RelayRecord.fromRow(r)],
    );
  }

  void _reload() => setState(() => _records = _load());

  /// Screens at least this wide show LCM and SCM side by side.
  static const _twoTablesWidth = 760.0;
  static const _compact = VisualDensity(horizontal: -2, vertical: -3);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Team Records')),
      body: FutureBuilder<_Records>(
        future: _records,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          final ages = recordAges(data.individual, _gender);
          if (_age != null && !ages.contains(_age)) _age = null;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= _twoTablesWidth;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _filters(ages),
                    if (wide)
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
                                      ..._table(data, c),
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
                      ..._table(data, _course),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Text(
                        _relays
                            ? 'Relays swum for the club. Tied times share '
                                  'a place.'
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

  Widget _filters(List<int> ages) {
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
          if (!_relays)
            DropdownMenu<int?>(
              key: ValueKey('age-$_gender-${ages.join(',')}'),
              width: 150,
              label: const Text('Age'),
              initialSelection: _age,
              dropdownMenuEntries: [
                const DropdownMenuEntry(value: null, label: 'All-time'),
                for (final a in ages)
                  DropdownMenuEntry(value: a, label: 'Age $a'),
              ],
              onSelected: (v) => setState(() => _age = v),
            ),
        ],
      ),
    );
  }

  /// The records of one course: a heading per event, then its top 3.
  List<Widget> _table(_Records data, String course) {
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
        gender: _gender,
      );
      if (groups.isEmpty) return [empty()];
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
            ),
        ],
      ];
    }

    final groups = recordsByEvent(
      data.individual,
      course: course,
      gender: _gender,
      age: _age,
    );
    if (groups.isEmpty) return [empty()];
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

  /// "1  29.90 - Ana Reyes" with "(Meet - Date)" underneath.
  Widget _line({
    required int place,
    required int time,
    required String name,
    required String meet,
    required DateTime date,
    DateTime? endDate,
    bool wrapName = false,
  }) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -3),
      leading: CircleAvatar(radius: 12, child: Text('$place')),
      minLeadingWidth: 24,
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: formatSwimTime(time),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            TextSpan(text: ' - $name'),
          ],
        ),
        maxLines: wrapName ? 3 : 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '($meet - ${formatDateRange(date, endDate)})',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
