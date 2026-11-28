import 'package:material_ui/material_ui.dart';

import '../hytek.dart';
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'swimmer_form.dart';

/// Lets the coach pick a Hy-Tek results PDF, then opens the check screen.
/// Returns true when times were saved.
Future<bool> uploadHytekResults(BuildContext context, Membership club) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  if (!canReadPdfs) {
    say('Uploading results works in the web app for now.');
    return false;
  }
  PickedPdf? picked;
  try {
    picked = await pickPdfText();
  } catch (e) {
    say(
      'Could not read that PDF. Check your internet connection and '
      'try again.',
    );
    return false;
  }
  if (picked == null || !context.mounted) return false;
  final meet = parseHytekResults(picked.text);
  if (meet.swims.isEmpty) {
    say(
      'No swims found in ${picked.fileName}. Only Hy-Tek Meet Manager '
      'results PDFs can be read.',
    );
    return false;
  }
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ImportResultsScreen(
        club: club,
        meet: meet,
        fileName: picked!.fileName,
      ),
    ),
  );
  return saved == true;
}

/// Everything the check screen needs from the database.
class _ClubSide {
  _ClubSide(this.swimmers, this.groups, this.teamNames, this.aliases);
  final List<Swimmer> swimmers; // active
  final List<Group> groups;
  final List<String> teamNames;
  final Map<String, String> aliases; // name key -> swimmer id
}

/// One person in the results (all their swims), and what to do with them.
class _Person {
  _Person(this.key, this.swims);
  final String key;
  final List<HytekSwim> swims;
  HytekSwim get first => swims.first;

  /// The app swimmer these times go to (null = skip).
  String? swimmerId;

  /// True when the coach linked the name by hand ("Same as..."), so it
  /// is remembered for next time.
  bool linked = false;

  /// True when the coach added this person as a new swimmer.
  bool added = false;

  /// True when the app found the swimmer by itself (decides which list
  /// the person is shown in, even after the coach changes it).
  bool autoMatched = false;
}

/// Shows what was read from the PDF: the meet, the club's swimmers found
/// in it, and names not found (to add, link or skip). Then saves.
class ImportResultsScreen extends StatefulWidget {
  const ImportResultsScreen({
    super.key,
    required this.club,
    required this.meet,
    required this.fileName,
  });
  final Membership club;
  final HytekMeet meet;
  final String fileName;

  @override
  State<ImportResultsScreen> createState() => _ImportResultsScreenState();
}

class _ImportResultsScreenState extends State<ImportResultsScreen> {
  late final _meetName = TextEditingController(
    text: widget.meet.meetName ?? '',
  );
  late DateTime? _date = widget.meet.startDate;
  String? _course;
  late Future<_ClubSide> _side = _load();
  Set<String>? _teams; // the club's teams in this file
  List<_Person> _people = [];
  bool _saving = false;

  @override
  void dispose() {
    _meetName.dispose();
    super.dispose();
  }

  Future<_ClubSide> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', clubId)
          .eq('status', 'active')
          .order('last_name')
          .order('first_name'),
      db.from('groups').select().eq('club_id', clubId),
      db.from('clubs').select('team_names').eq('id', clubId),
      db
          .from('swimmer_name_aliases')
          .select('name_key, swimmer_id')
          .eq('club_id', clubId),
    ]);
    final clubRows = results[2];
    final side = _ClubSide(
      [for (final r in results[0]) Swimmer.fromRow(r)],
      sortGroups([for (final r in results[1]) Group.fromRow(r)]),
      clubRows.isEmpty
          ? const []
          : [
              for (final t in (clubRows.first['team_names'] as List?) ?? [])
                t as String,
            ],
      {
        for (final r in results[3])
          r['name_key'] as String: r['swimmer_id'] as String,
      },
    );
    _setUp(side);
    return side;
  }

  List<NamedSwimmer> _named(_ClubSide side) => [
    for (final s in side.swimmers) NamedSwimmer(s.id, s.firstName, s.lastName),
  ];

  /// Picks the club's teams in the file (first time only) and sorts the
  /// swims into people.
  void _setUp(_ClubSide side) {
    final named = _named(side);
    if (_teams == null) {
      final ours = {
        for (final t in widget.meet.teams)
          if (isOurTeam(t.key, side.teamNames)) t.key,
      };
      if (ours.isEmpty) {
        // No saved team names match: take the teams where the club's
        // swimmers were found.
        for (final s in widget.meet.swims) {
          if (matchSwimmer(s, named, side.aliases) != null) ours.add(s.team);
        }
      }
      _teams = ours;
    }
    final old = {for (final p in _people) p.key: p};
    final byKey = <String, List<HytekSwim>>{};
    for (final s in widget.meet.swims) {
      if (!_teams!.contains(s.team)) continue;
      byKey.putIfAbsent(s.nameKey, () => []).add(s);
    }
    _people = [
      for (final e in byKey.entries)
        old[e.key] ??
            (_Person(e.key, e.value)
              ..swimmerId = matchSwimmer(e.value.first, named, side.aliases)
              ..autoMatched =
                  matchSwimmer(e.value.first, named, side.aliases) != null),
    ]..sort((a, b) => a.first.displayName.compareTo(b.first.displayName));
  }

  Swimmer? _swimmer(_ClubSide side, String? id) {
    for (final s in side.swimmers) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 30),
      lastDate: now,
      helpText: 'First day of the meet',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _addSwimmer(_ClubSide side, _Person p) async {
    final s = p.first;
    final form = await showSwimmerForm(
      context,
      groups: side.groups,
      firstName: s.firstName,
      lastName: s.lastName,
      gender: s.gender,
      note:
          'From the results: ${s.displayName}, ${s.team}'
          '${s.age == null ? '' : ', age ${s.age} at the meet'}.',
    );
    if (form == null || !mounted) return;
    String? id;
    final ok = await runAction(context, () async {
      final row = await db
          .from('swimmers')
          .insert({
            'club_id': widget.club.clubId,
            'first_name': form.firstName,
            'last_name': form.lastName,
            'birth_date': dbDate(form.birthDate),
            'gender': form.gender,
            'current_group_id': form.groupId,
          })
          .select(swimmerColumns)
          .single();
      side.swimmers.add(Swimmer.fromRow(row));
      id = row['id'] as String;
    }, done: '${form.firstName} ${form.lastName} added to the club.');
    if (ok && mounted) {
      setState(() {
        p.swimmerId = id;
        p.added = true;
        p.linked = false;
      });
    }
  }

  Future<void> _sameAs(_ClubSide side, _Person p) async {
    final named = _named(side);
    final likely = likelySwimmers(p.first, named);
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _PickSwimmerDialog(
        printedName: p.first.displayName,
        swimmers: side.swimmers,
        likelyIds: [for (final s in likely) s.id],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      p.swimmerId = picked;
      p.linked = true;
      p.added = false;
    });
  }

  void _skip(_Person p) => setState(() {
    p.swimmerId = null;
    p.linked = false;
    p.added = false;
  });

  String _courseOf(HytekSwim s) => s.course ?? _course ?? '';

  Future<void> _save(_ClubSide side) async {
    final messenger = ScaffoldMessenger.of(context);
    String? problem;
    final chosen = _people.where((p) => p.swimmerId != null).toList();
    if (_meetName.text.trim().isEmpty) {
      problem = 'Type the meet name.';
    } else if (_date == null) {
      problem = 'Pick the date of the meet.';
    } else if (widget.meet.needsCourse && _course == null) {
      problem = 'Pick long course or short course.';
    } else if (chosen.isEmpty) {
      problem = 'There are no swimmers to save times for.';
    }
    if (problem != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final rows = [
      for (final p in chosen)
        for (final s in p.swims)
          {
            'swimmer_id': p.swimmerId,
            'course': _courseOf(s),
            'stroke': s.stroke,
            'distance': s.distance,
            'time_cs': s.timeCs,
          },
    ];
    final aliases = [
      for (final p in chosen)
        if (p.linked) {'name_key': p.key, 'swimmer_id': p.swimmerId},
    ];
    setState(() => _saving = true);
    Map<String, dynamic>? result;
    final ok = await runAction(context, () async {
      final r = await db.rpc(
        'import_swim_results',
        params: {
          'p_club_id': widget.club.clubId,
          'p_meet_name': _meetName.text.trim(),
          'p_swim_date': dbDate(_date!),
          'p_rows': rows,
          'p_aliases': aliases,
          'p_file_name': widget.fileName,
        },
      );
      result = Map<String, dynamic>.from(r as Map);
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok || result == null) return;
    final added = result!['added'] as int? ?? 0;
    final pbs = result!['new_pbs'] as int? ?? 0;
    final dupes = result!['already_saved'] as int? ?? 0;
    final skipped = result!['skipped'] as int? ?? 0;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(added == 0 ? 'Nothing new to save' : 'Results saved'),
        content: Text(
          [
            '$added ${added == 1 ? 'time' : 'times'} saved'
                '${pbs > 0 ? ', including $pbs new PB${pbs == 1 ? '' : 's'}' : ''}.',
            if (dupes > 0)
              '$dupes ${dupes == 1 ? 'was' : 'were'} already saved, so '
                  '${dupes == 1 ? 'it was' : 'they were'} left as they are.',
            if (skipped > 0)
              '$skipped not kept (events the app doesn\'t track, like '
                  '100 IM long course, or a date before the swimmer was born).',
            if (added > 0)
              'If something looks wrong, you can undo this upload from '
                  'the Times tab.',
          ].join('\n\n'),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context, added > 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Check the results')),
      body: FutureBuilder<_ClubSide>(
        future: _side,
        builder: (context, snapshot) {
          final side = snapshot.data;
          if (side == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _side = _load()),
            );
          }
          return _body(context, side);
        },
      ),
    );
  }

  Widget _body(BuildContext context, _ClubSide side) {
    final text = Theme.of(context).textTheme;
    final found = _people.where((p) => p.autoMatched).toList();
    final others = _people.where((p) => !p.autoMatched).toList();
    final count = _people
        .where((p) => p.swimmerId != null)
        .fold<int>(0, (n, p) => n + p.swims.length);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  'From ${widget.fileName}. Check the details, then save.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: TextField(
                  controller: _meetName,
                  decoration: const InputDecoration(labelText: 'Meet name'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.event),
                      label: Text(
                        _date == null ? 'Pick the date' : formatDate(_date!),
                      ),
                    ),
                    if (widget.meet.dateIsGuess)
                      Text(
                        'Check the date: the PDF could mean another day.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.meet.needsCourse) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'This PDF doesn\'t say the pool length. Pick one:',
                    style: text.bodyMedium,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<String>(
                    emptySelectionAllowed: true,
                    segments: const [
                      ButtonSegment(
                        value: 'lcm',
                        label: Text('LCM (50 m pool)'),
                      ),
                      ButtonSegment(
                        value: 'scm',
                        label: Text('SCM (25 m pool)'),
                      ),
                    ],
                    selected: {?_course},
                    onSelectionChanged: (s) =>
                        setState(() => _course = s.isEmpty ? null : s.first),
                  ),
                ),
              ],
              _heading(context, 'Your team in this PDF'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  side.teamNames.isEmpty
                      ? 'Tick your club. The head coach can save your team '
                            'names (like XSSJ) in the Club tab so they are '
                            'ticked by themselves next time.'
                      : 'Saved team names: ${side.teamNames.join(', ')}. '
                            'Tick any others that are your club.',
                  style: text.bodySmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final t in widget.meet.teams)
                      FilterChip(
                        label: Text('${t.key} (${t.value})'),
                        selected: _teams!.contains(t.key),
                        onSelected: (on) => setState(() {
                          on ? _teams!.add(t.key) : _teams!.remove(t.key);
                          _setUp(side);
                        }),
                      ),
                  ],
                ),
              ),
              if (_teams!.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Tick your team above to see its swimmers.'),
                ),
              if (found.isNotEmpty) ...[
                _heading(context, 'Swimmers found (${found.length})'),
                for (final p in found) _personTile(side, p),
              ],
              if (others.isNotEmpty) ...[
                _heading(context, 'Names not found (${others.length})'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Add them as new swimmers, link them to a swimmer '
                    'already in the app (for a name spelled differently), '
                    'or skip them.',
                    style: text.bodySmall,
                  ),
                ),
                for (final p in others) _personTile(side, p),
              ],
              if (widget.meet.skippedEvents.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    'Left out: ${widget.meet.skippedEvents.length} relay or '
                    'other events that aren\'t personal bests.',
                    style: text.bodySmall,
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
                onPressed: _saving || count == 0 ? null : () => _save(side),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_alt),
                label: Text(
                  count == 0
                      ? 'No times to save yet'
                      : 'Save $count ${count == 1 ? 'time' : 'times'}',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _personTile(_ClubSide side, _Person p) {
    final s = p.first;
    final swimmer = _swimmer(side, p.swimmerId);
    final status = swimmer == null
        ? 'Skipped'
        : p.added
        ? 'Added as ${swimmer.fullName}'
        : p.linked
        ? 'Linked to ${swimmer.fullName}'
        : swimmer.fullName;
    final events = [
      for (final w in p.swims)
        '${SwimEvent(w.stroke, w.distance).label} ${formatSwimTime(w.timeCs)}',
    ].join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${s.displayName}'
                    '${s.age == null ? '' : ' (${s.age})'}  ·  ${s.team}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(
                  swimmer == null ? Icons.block : Icons.check_circle,
                  size: 18,
                  color: swimmer == null
                      ? Theme.of(context).colorScheme.outline
                      : Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    status,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
            const SizedBox(height: 4),
            Text(events, style: Theme.of(context).textTheme.bodySmall),
            Wrap(
              spacing: 4,
              children: [
                if (!p.added)
                  TextButton(
                    onPressed: () => _addSwimmer(side, p),
                    child: const Text('Add as new swimmer'),
                  ),
                TextButton(
                  onPressed: () => _sameAs(side, p),
                  child: Text(
                    p.autoMatched ? 'Not them? Change' : 'Same as...',
                  ),
                ),
                if (swimmer != null)
                  TextButton(
                    onPressed: () => _skip(p),
                    child: const Text('Skip'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Same as...": pick the club swimmer a printed name belongs to.
class _PickSwimmerDialog extends StatefulWidget {
  const _PickSwimmerDialog({
    required this.printedName,
    required this.swimmers,
    required this.likelyIds,
  });
  final String printedName;
  final List<Swimmer> swimmers;
  final List<String> likelyIds;

  @override
  State<_PickSwimmerDialog> createState() => _PickSwimmerDialogState();
}

class _PickSwimmerDialogState extends State<_PickSwimmerDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final q = normalizeName(_search);
    final likely = [
      for (final id in widget.likelyIds)
        ...widget.swimmers.where((s) => s.id == id),
    ];
    final rest = widget.swimmers.where((s) => !widget.likelyIds.contains(s.id));
    final list = [...likely, ...rest]
        .where(
          (s) => q.isEmpty || nameKeyOf(s.firstName, s.lastName).contains(q),
        )
        .toList();
    return AlertDialog(
      title: Text('Who is ${widget.printedName}?'),
      content: SizedBox(
        width: 400,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search swimmers',
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('No swimmer with that name.'))
                  : ListView(
                      children: [
                        for (final s in list)
                          ListTile(
                            dense: true,
                            title: Text(s.fullName),
                            subtitle: Text('Age ${ageOn(s.birthDate)}'),
                            trailing: widget.likelyIds.contains(s.id)
                                ? const Text('Likely')
                                : null,
                            onTap: () => Navigator.pop(context, s.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
