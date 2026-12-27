import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../hytek.dart' show nameKeyOf;
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

/// A name from the results that isn't in the app yet.
class NewSwimmerCandidate {
  NewSwimmerCandidate({
    required this.key,
    required this.firstName,
    required this.lastName,
    required this.gender,
    required this.age,
    required this.team,
    this.birthDate,
  });

  /// The printed name's key (see nameKeyOf), to link the new swimmer back.
  final String key;
  final String firstName;
  final String lastName;
  final String? gender;

  /// Age at the meet, as printed.
  final int? age;
  final String team;

  /// When the report prints it (Top Times reports do).
  final DateTime? birthDate;
}

/// Opens the "Add swimmers from the results" list. Returns the swimmers
/// that were added, by candidate key.
Future<Map<String, Swimmer>> addSwimmersFromResults(
  BuildContext context, {
  required Membership club,
  required List<NewSwimmerCandidate> candidates,
  required List<Group> groups,
  required DateTime? meetDate,
  List<Swimmer> existing = const [],
}) async {
  final added = await Navigator.of(context).push<Map<String, Swimmer>>(
    MaterialPageRoute(
      builder: (_) => _BulkAddScreen(
        club: club,
        candidates: candidates,
        groups: groups,
        meetDate: meetDate,
        existing: existing,
      ),
    ),
  );
  return added ?? const {};
}

/// Reads a birthday typed as day/month/year ("14/03/2013", "14-3-2013",
/// "14.03.13"). Null when it can't be read or is in the future.
DateTime? parseBirthday(String text, {DateTime? today}) {
  final m = RegExp(
    r'^\s*(\d{1,2})\s*[/.\-\s]\s*(\d{1,2})\s*[/.\-\s]\s*(\d{2}|\d{4})\s*$',
  ).firstMatch(text);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  var year = int.parse(m.group(3)!);
  final now = today ?? DateTime.now();
  if (year < 100) year += year > now.year % 100 ? 1900 : 2000;
  if (month < 1 || month > 12 || day < 1) return null;
  final d = DateTime(year, month, day);
  if (d.month != month || d.isAfter(now)) return null;
  return d;
}

class _Row {
  _Row(this.c)
    : first = TextEditingController(text: c.firstName),
      last = TextEditingController(text: c.lastName),
      gender = c.gender;
  final NewSwimmerCandidate c;
  final TextEditingController first;
  final TextEditingController last;
  late final TextEditingController birthday = TextEditingController(
    text: c.birthDate == null
        ? ''
        : '${c.birthDate!.day.toString().padLeft(2, '0')}/'
              '${c.birthDate!.month.toString().padLeft(2, '0')}/'
              '${c.birthDate!.year}',
  );
  String? gender;
  bool include = true;

  DateTime? get birthDate => parseBirthday(birthday.text);

  void dispose() {
    first.dispose();
    last.dispose();
    birthday.dispose();
  }
}

class _BulkAddScreen extends StatefulWidget {
  const _BulkAddScreen({
    required this.club,
    required this.candidates,
    required this.groups,
    required this.meetDate,
    required this.existing,
  });
  final Membership club;
  final List<NewSwimmerCandidate> candidates;
  final List<Group> groups;
  final DateTime? meetDate;

  /// The club's swimmers: the same name and birthday is the same swimmer,
  /// so they are linked instead of added again.
  final List<Swimmer> existing;

  @override
  State<_BulkAddScreen> createState() => _BulkAddScreenState();
}

class _BulkAddScreenState extends State<_BulkAddScreen> {
  late final List<_Row> _rows = [for (final c in widget.candidates) _Row(c)];
  String? _groupId;
  bool _saving = false;

  /// Ticked that the parents agreed. Needed to add the swimmers.
  bool _consent = false;
  bool _tried = false; // after a save attempt, show every problem

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  /// What's still missing on a row, or null when it's ready.
  String? _problem(_Row r) {
    if (r.first.text.trim().isEmpty || r.last.text.trim().isEmpty) {
      return 'Enter a first and last name.';
    }
    if (r.birthday.text.trim().isEmpty) return 'Type the birthday.';
    if (r.birthDate == null) return 'Type the birthday like 14/03/2013.';
    if (r.gender == null) return 'Choose male or female.';
    return null;
  }

  /// A gentle warning when the birthday doesn't fit the age printed in
  /// the results.
  String? _ageWarning(_Row r) {
    final b = r.birthDate;
    final age = r.c.age;
    final on = widget.meetDate;
    if (b == null || age == null || on == null) return null;
    final real = ageOn(b, on);
    if ((real - age).abs() <= 1) return null;
    return 'That makes them $real at the meet, but the results say $age.';
  }

  Future<void> _save() async {
    final chosen = _rows.where((r) => r.include).toList();
    if (chosen.isEmpty) return;
    final notReady = chosen.where((r) => _problem(r) != null).length;
    if (notReady > 0) {
      setState(() => _tried = true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '$notReady ${notReady == 1 ? 'swimmer needs' : 'swimmers need'} '
              'more details (see the red notes), or untick them.',
            ),
          ),
        );
      return;
    }
    if (!_consent) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Tick the box at the end of the list once the parents or '
              'guardians have agreed.',
            ),
          ),
        );
      return;
    }
    setState(() => _saving = true);
    final added = <String, Swimmer>{};
    // Same name and birthday = same swimmer: link to the one already in
    // the club, and add someone listed twice only once.
    String same(String first, String last, DateTime b) =>
        '${nameKeyOf(first, last)}|${dbDate(b)}';
    final known = {
      for (final s in widget.existing)
        same(s.firstName, s.lastName, s.birthDate): s,
    };
    final toInsert = <String, List<_Row>>{};
    var linked = 0;
    for (final r in chosen) {
      final k = same(r.first.text, r.last.text, r.birthDate!);
      final already = known[k];
      if (already != null) {
        added[r.c.key] = already;
        linked++;
      } else {
        toInsert.putIfAbsent(k, () => []).add(r);
      }
    }
    final newCount = toInsert.length;
    final ok = await runAction(
      context,
      () async {
        if (toInsert.isEmpty) return;
        final groups = toInsert.values.toList();
        final inserted = await db
            .from('swimmers')
            .insert([
              for (final g in groups)
                {
                  'club_id': widget.club.clubId,
                  'first_name': g.first.first.text.trim(),
                  'last_name': g.first.last.text.trim(),
                  'birth_date': dbDate(g.first.birthDate!),
                  'gender': g.first.gender,
                  'current_group_id': _groupId,
                },
            ])
            .select(swimmerColumns);
        // The rows come back in the order they were sent.
        for (var i = 0; i < inserted.length && i < groups.length; i++) {
          final swimmer = Swimmer.fromRow(inserted[i]);
          for (final r in groups[i]) {
            added[r.c.key] = swimmer;
          }
        }
      },
      done: [
        if (newCount > 0)
          '$newCount ${newCount == 1 ? 'swimmer' : 'swimmers'} added to the club.',
        if (linked > 0)
          '$linked already in the club, so their times go to them.',
      ].join(' '),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, added);
  }

  @override
  Widget build(BuildContext context) {
    final count = _rows.where((r) => r.include).length;
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Add swimmers from the results'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    'The names and male/female come from the results. Type '
                    'each birthday that is still empty (day/month/year), '
                    'check the rest, then add them. Untick anyone who '
                    'isn\'t in your club.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: _groupId,
                    decoration: const InputDecoration(
                      labelText: 'Group for all of them',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('No group yet (Unassigned)'),
                      ),
                      for (final g in widget.groups)
                        DropdownMenuItem(
                          value: g.id,
                          child: Text('${g.name} (level ${g.level})'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _groupId = v),
                  ),
                ),
                for (final r in _rows) _rowCard(r),
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                  title: const Text(
                    'For everyone ticked, a parent or guardian agreed to the '
                    'club keeping this in SwimHQ (or the swimmer did, if 18 '
                    'or older).',
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving || count == 0 ? null : _save,
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.group_add),
                  label: Text(
                    count == 0
                        ? 'Nobody ticked'
                        : 'Add $count ${count == 1 ? 'swimmer' : 'swimmers'}',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rowCard(_Row r) {
    final error = Theme.of(context).colorScheme.error;
    final problem = r.include && (_tried || r.birthday.text.isNotEmpty)
        ? _problem(r)
        : null;
    final warning = r.include ? _ageWarning(r) : null;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: const EdgeInsets.only(left: 8),
              controlAffinity: ListTileControlAffinity.leading,
              value: r.include,
              onChanged: (v) => setState(() => r.include = v ?? false),
              title: Text(
                '${r.c.firstName} ${r.c.lastName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                [
                  r.c.team,
                  if (r.c.age != null)
                    r.c.birthDate == null
                        ? 'age ${r.c.age} at the meet'
                        : 'age ${r.c.age}',
                ].join('  ·  '),
              ),
            ),
            if (r.include)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: 150,
                          child: TextField(
                            controller: r.first,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'First name',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: TextField(
                            controller: r.last,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Last name',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: TextField(
                            controller: r.birthday,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: 'Birthday',
                              hintText: 'dd/mm/yyyy',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      emptySelectionAllowed: true,
                      segments: const [
                        ButtonSegment(value: 'male', label: Text('Male')),
                        ButtonSegment(value: 'female', label: Text('Female')),
                      ],
                      selected: {?r.gender},
                      onSelectionChanged: (s) =>
                          setState(() => r.gender = s.isEmpty ? null : s.first),
                    ),
                    if (problem != null || warning != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          problem ?? warning!,
                          style: TextStyle(color: error),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
