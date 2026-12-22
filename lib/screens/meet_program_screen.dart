import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../export/export.dart';
import '../hytek.dart' show NamedSwimmer;
import '../import/pdf_picker.dart';
import '../meet_program.dart';
import '../models.dart';
import '../widgets/common.dart';

/// "Swimmer events from meet program": the coach uploads one or more
/// Hy-Tek meet programs (heat sheets, e.g. Day 3 AM and PM) and gets a
/// list of the club's swims with event, heat, lane, seed, when to go to
/// the ready bench and an estimated race time, to save as PDF or Excel.
class MeetProgramScreen extends StatefulWidget {
  const MeetProgramScreen({super.key, required this.club});
  final Membership club;

  @override
  State<MeetProgramScreen> createState() => _MeetProgramScreenState();
}

class _Upload {
  _Upload(this.program) : start = TextEditingController();
  final MeetProgram program;
  final TextEditingController start;
}

class _MeetProgramScreenState extends State<MeetProgramScreen> {
  final _teams = TextEditingController();
  final _others = TextEditingController();
  final _title = TextEditingController();
  final _bench = [
    TextEditingController(text: '12'),
    TextEditingController(text: '10'),
    TextEditingController(text: '7'),
    TextEditingController(text: '5'),
  ];
  bool _matchRoster = true;

  /// Collated per swimmer instead of program order (event and heat).
  bool _bySwimmer = false;
  bool _reading = false;
  final _uploads = <_Upload>[];
  List<NamedSwimmer> _roster = const [];
  late final Future<void> _loading = _load();

  @override
  void dispose() {
    for (final c in [_teams, _others, _title, ..._bench]) {
      c.dispose();
    }
    for (final u in _uploads) {
      u.start.dispose();
    }
    super.dispose();
  }

  /// The club's team names (as set in Club Management) and its swimmers.
  Future<void> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      selectAllRows(
        () => db
            .from('swimmers')
            .select('id, first_name, last_name, birth_date')
            .eq('club_id', clubId)
            .eq('status', 'active')
            .order('id'),
      ),
      db.from('clubs').select('team_names').eq('id', clubId),
    ]);
    _roster = [
      for (final r in results[0])
        NamedSwimmer(
          r['id'] as String,
          r['first_name'] as String? ?? '',
          r['last_name'] as String? ?? '',
          DateTime.tryParse(r['birth_date'] as String? ?? ''),
        ),
    ];
    final names = [
      if (results[1].isNotEmpty)
        for (final t in (results[1].first['team_names'] as List?) ?? [])
          t as String,
    ];
    if (_teams.text.isEmpty) _teams.text = names.join(', ');
  }

  List<String> get _teamNames => [
    for (final t in _teams.text.split(','))
      if (t.trim().isNotEmpty) t.trim(),
  ];

  BenchRule get _rule {
    int v(int i, int fallback) =>
        int.tryParse(_bench[i].text.trim()) ?? fallback;
    return BenchRule(
      heats50: v(0, 12),
      heats100: v(1, 10),
      heats200: v(2, 7),
      heatsLonger: v(3, 5),
    );
  }

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (!canReadPdfs) {
      say('Reading meet programs works in the web app for now.');
      return;
    }
    setState(() => _reading = true);
    PickedPdfWords? picked;
    try {
      picked = await pickPdfWords();
    } catch (_) {
      say(
        'Could not read that PDF. Check that it opens on this device and '
        'that you are online, then try again.',
      );
    }
    if (!mounted) return;
    setState(() => _reading = false);
    if (picked == null) return;
    final program = parseMeetProgram(
      picked.pagesJson,
      fileName: picked.fileName,
    );
    if (program.entries.isEmpty) {
      say(
        'No heats found in ${picked.fileName}. Upload a Hy-Tek "Meet '
        'Program" (heat sheet) with lines like "Event 301 Boys 8-9 50 LC '
        'Meter Freestyle" and "Heat 1 of 14 Finals".',
      );
      return;
    }
    setState(() {
      _uploads.add(_Upload(program));
      if (_title.text.isEmpty && program.meetName.isNotEmpty) {
        _title.text = 'Events Summary';
      }
    });
    if (_teamNames.isEmpty) {
      say(
        'Type your team name as printed in the program (the Team column), '
        'for example ${program.teams.first.key}.',
      );
    }
  }

  /// Every upload with the club's swims, timed.
  List<ProgramSection> _sections() {
    final search = ProgramSearch(
      teamNames: _teamNames,
      roster: _roster,
      matchRoster: _matchRoster,
      otherNames: splitNameList(_others.text),
    );
    final rule = _rule;
    return [
      for (final u in _uploads)
        () {
          final swims = findSwims(u.program, search);
          final start = parseClock(u.start.text);
          estimateTimes(u.program, swims, start, rule: rule);
          return ProgramSection(u.program, swims, start);
        }(),
    ];
  }

  String get _titleText =>
      _title.text.trim().isEmpty ? 'Events Summary' : _title.text.trim();

  Future<void> _save(String how, List<ProgramSection> sections) async {
    final messenger = ScaffoldMessenger.of(context);
    final subtitle = summarySubtitle(widget.club.clubName, sections);
    try {
      if (how == 'excel') {
        await saveTextFile(
          '${_titleText.replaceAll(RegExp(r'[^\w\- ]'), '')}.csv',
          toCsv(summaryRows(sections, bySwimmer: _bySwimmer)),
          'text/csv;charset=utf-8',
        );
      } else {
        await printHtml(
          summaryHtml(
            title: _titleText,
            subtitle: subtitle,
            sections: sections,
            rule: _rule,
            bySwimmer: _bySwimmer,
          ),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Events from meet program'),
        actions: const [TopBarEnd()],
      ),
      body: FutureBuilder<void>(
        future: _loading,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const LoadState();
          }
          return PageWidth(child: _body(context));
        },
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final sections = _sections();
    final total = sections.fold<int>(0, (n, s) => n + s.swims.length);
    final note = otherTeamNote(sections);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Upload the meet program (heat sheet) PDFs, for example the AM '
          'and PM sessions. SwimHQ finds your swimmers and lists their '
          'event, heat, lane, seed time and when to go to the ready bench.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        Text('1. Who to look for', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _teams,
          decoration: const InputDecoration(
            labelText: 'Team abbreviation or short name in the program',
            helperText:
                'As printed in the Team column. Separate more than one '
                'with commas, e.g. XSSJ, San Juan City',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _matchRoster,
          onChanged: (v) => setState(() => _matchRoster = v),
          title: const Text('Also find our roster swimmers under other teams'),
          subtitle: Text(
            'Matches names from your roster (${_roster.length} swimmers) '
            'with the right age, wherever they are listed. Marked with *.',
          ),
        ),
        TextField(
          controller: _others,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: 'Other swimmers to look for (optional)',
            helperText:
                'One name per line, e.g. Titus Sia. For swimmers listed '
                'under another team who are not on your roster.',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        Text('2. Meet programs', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final u in _uploads) _uploadCard(u, sections),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: _reading ? null : _add,
            icon: _reading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file),
            label: Text(
              _uploads.isEmpty
                  ? 'Upload meet program PDF'
                  : 'Add another session',
            ),
          ),
        ),
        if (_uploads.isNotEmpty) ...[
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Ready bench call'),
            subtitle: Text(
              'Heats before the race: ${_bench.map((c) => c.text).join(' / ')} '
              '(50s / 100s / 200s / longer)',
            ),
            children: [
              Row(
                children: [
                  for (final (i, label) in [
                    '50s',
                    '100s',
                    '200s',
                    'Longer',
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _bench[i],
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: label,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
          const SizedBox(height: 12),
          Text('3. Summary', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Title',
              helperText: 'e.g. Day 5 - Events Summary',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.format_list_numbered),
                label: Text('By event and heat'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.person_outline),
                label: Text('By swimmer'),
              ),
            ],
            selected: {_bySwimmer},
            onSelectionChanged: (v) => setState(() => _bySwimmer = v.first),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: total == 0 || !canExport
                    ? null
                    : () => _save('pdf', sections),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Save as PDF'),
              ),
              OutlinedButton.icon(
                onPressed: total == 0 || !canExport
                    ? null
                    : () => _save('excel', sections),
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Download Excel'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            summarySubtitle(widget.club.clubName, sections),
            style: theme.textTheme.bodySmall,
          ),
          if (_bySwimmer)
            ..._bySwimmerList(context, sections)
          else
            for (final sec in sections) ..._sectionList(context, sec),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(note, style: theme.textTheme.bodySmall),
            ),
        ],
      ],
    );
  }

  Widget _uploadCard(_Upload u, List<ProgramSection> sections) {
    final sec = sections.firstWhere((s) => s.program == u.program);
    final p = u.program;
    final printed = p.entries.any((e) => e.printedStart != null);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.session,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _uploads.remove(u);
                    u.start.dispose();
                  }),
                ),
              ],
            ),
            Text(
              '${p.fileName} · ${p.heats.length} heats · '
              '${sec.swims.length} of our swims',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 260,
              child: TextField(
                controller: u.start,
                decoration: InputDecoration(
                  labelText: 'Session start time (optional)',
                  hintText: '7:30 AM',
                  helperText: printed
                      ? 'Heat times printed in the program are used too'
                      : 'Fills in estimated race times',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Every swim, a swimmer's swims together (all sessions).
  List<Widget> _bySwimmerList(
    BuildContext context,
    List<ProgramSection> sections,
  ) {
    final theme = Theme.of(context);
    final rows = swimsBySwimmer(sections);
    final out = <Widget>[];
    String? last;
    for (final (sec, s) in rows) {
      final who = swimmerLabel(s);
      if (who != last) {
        last = who;
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Text(who, style: theme.textTheme.titleSmall),
          ),
        );
      }
      out.add(
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            dense: true,
            title: Text(eventLabel(s.entry)),
            subtitle: Text(
              '${sec.program.session} · ${heatLaneLabel(s.entry)} · '
              'Seed ${s.entry.seed}\nReady bench: ${benchLabel(s)}',
            ),
            isThreeLine: true,
            trailing: s.raceTime == null
                ? null
                : Text(
                    clockText(s.raceTime!),
                    style: theme.textTheme.labelLarge,
                  ),
          ),
        ),
      );
    }
    return out;
  }

  List<Widget> _sectionList(BuildContext context, ProgramSection sec) {
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(
          '${sec.program.session} · ${sec.swims.length} swims',
          style: theme.textTheme.titleSmall,
        ),
      ),
      if (sec.swims.isEmpty)
        const Text('None of our swimmers found in this session.'),
      for (final s in sec.swims)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            dense: true,
            leading: CircleAvatar(
              radius: 18,
              child: Text(
                s.entry.eventNumber,
                style: const TextStyle(fontSize: 11),
              ),
            ),
            title: Text(swimmerLabel(s)),
            subtitle: Text(
              '${s.entry.ageGroup} ${s.entry.race} · Heat ${s.entry.heat}, '
              'Lane ${s.entry.lane} · Seed ${s.entry.seed}\n'
              'Ready bench: ${benchLabel(s)}',
            ),
            isThreeLine: true,
            trailing: s.raceTime == null
                ? null
                : Text(
                    clockText(s.raceTime!),
                    style: theme.textTheme.labelLarge,
                  ),
          ),
        ),
    ];
  }
}
