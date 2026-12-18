import 'package:material_ui/material_ui.dart';

import '../export/export.dart';
import '../logic.dart';
import '../meet_splits.dart';
import '../models.dart';
import '../widgets/common.dart';

/// Coaches pick a meet whose meet program was uploaded, to type splits.
class MeetSplitsPickScreen extends StatefulWidget {
  const MeetSplitsPickScreen({super.key, required this.club});
  final Membership club;

  @override
  State<MeetSplitsPickScreen> createState() => _MeetSplitsPickScreenState();
}

class _MeetSplitsPickScreenState extends State<MeetSplitsPickScreen> {
  late Future<List<ClubEvent>> _meets = _load();

  /// Meets of the last year and upcoming ones that have program swims,
  /// newest first.
  Future<List<ClubEvent>> _load() async {
    final from = dateOnly().subtract(const Duration(days: 365));
    final rows = await db
        .from('events')
        .select(eventColumns)
        .eq('club_id', widget.club.clubId)
        .eq('kind', 'meet')
        .gte('end_date', dbDate(from))
        .order('start_date', ascending: false);
    final meets = [for (final r in rows) ClubEvent.fromRow(r)];
    if (meets.isEmpty) return meets;
    final withSwims = await db
        .from('event_files')
        .select('event_id')
        .eq('kind', 'program')
        .inFilter('event_id', [for (final m in meets) m.id]);
    final ids = {for (final r in withSwims) r['event_id'] as String};
    return [
      for (final m in meets)
        if (ids.contains(m.id)) m,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meet splits')),
      body: FutureBuilder<List<ClubEvent>>(
        future: _meets,
        builder: (context, snap) {
          final meets = snap.data;
          if (meets == null) {
            return LoadState(
              error: snap.error,
              onRetry: () => setState(() => _meets = _load()),
            );
          }
          if (meets.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No meets with a meet program yet. Open a meet on the Team '
                'Calendar and tap "Upload meet program" first. Then your '
                'swimmers\' events show here, ready for splits.',
              ),
            );
          }
          return PageWidth(
            child: ListView(
              children: [
                for (final m in meets)
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: Text(m.title),
                    subtitle: Text(eventWhen(m)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            MeetSplitsScreen(club: widget.club, meet: m),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Type the splits of each swim at one meet, and save the landscape
/// splits report as a PDF.
class MeetSplitsScreen extends StatefulWidget {
  const MeetSplitsScreen({super.key, required this.club, required this.meet});
  final Membership club;
  final ClubEvent meet;

  @override
  State<MeetSplitsScreen> createState() => _MeetSplitsScreenState();
}

class _MeetSplitsScreenState extends State<MeetSplitsScreen> {
  late Future<List<SplitSwim>> _swims = _load();
  String _search = '';

  Future<List<SplitSwim>> _load() async {
    final rows = await selectAllRows(
      () => db
          .from('event_program_swims')
          .select(
            'id, event_number, age_group, race, heat, lane, seed, session, '
            'relay_team, split_length, splits, sort, '
            'swimmers(first_name, last_name), event_files(uploaded_at)',
          )
          .eq('event_id', widget.meet.id)
          .order('id'),
    );
    // Program order: by file (upload order), then by place in the file.
    rows.sort((a, b) {
      final fa = ((a['event_files'] as Map?)?['uploaded_at'] ?? '') as String;
      final fb = ((b['event_files'] as Map?)?['uploaded_at'] ?? '') as String;
      final c = fa.compareTo(fb);
      if (c != 0) return c;
      return ((a['sort'] as num?) ?? 0).compareTo((b['sort'] as num?) ?? 0);
    });
    return [for (final r in rows) SplitSwim.fromRow(r)];
  }

  Future<void> _report(List<SplitSwim> swims) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!swims.any((s) => s.hasSplits)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Type some splits first.')),
      );
      return;
    }
    try {
      await printHtml(
        splitsReportHtml(
          title: '${widget.meet.title} - Splits Report',
          subtitle: '${widget.club.clubName} · ${eventWhen(widget.meet)}',
          swims: swims,
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SplitSwim>>(
      future: _swims,
      builder: (context, snap) {
        final swims = snap.data;
        return Scaffold(
          appBar: AppBar(
            title: Text('Splits · ${widget.meet.title}'),
            actions: [
              if (swims != null && canExport)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    onPressed: () => _report(swims),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Splits report'),
                  ),
                ),
            ],
          ),
          body: swims == null
              ? LoadState(
                  error: snap.error,
                  onRetry: () => setState(() => _swims = _load()),
                )
              : _list(context, swims),
        );
      },
    );
  }

  Widget _list(BuildContext context, List<SplitSwim> swims) {
    if (swims.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'No swims found in this meet\'s program. Check "Swimmers going" '
          'on the meet, then upload the meet program again.',
        ),
      );
    }
    final q = _search.trim().toLowerCase();
    final shown = [
      for (final s in swims)
        if (q.isEmpty ||
            s.swimmerName.toLowerCase().contains(q) ||
            s.eventNumber == q)
          s,
    ];
    final cards = <Widget>[];
    String? lastSession;
    for (final s in shown) {
      if (s.session != lastSession) {
        lastSession = s.session;
        cards.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text(
              s.session.isEmpty ? 'Program' : s.session,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        );
      }
      cards.add(_SplitCard(key: ValueKey(s.id), swim: s));
    }
    return PageWidth(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Find a swimmer or event number',
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
          const SizedBox(height: 4),
          Text(
            'Type the time at each split, from the start (as on the '
            'scoreboard). The last box is the final time. Lap times show '
            'underneath.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ...cards,
        ],
      ),
    );
  }
}

/// One swim: split length, a box per split, lap times, and Save.
class _SplitCard extends StatefulWidget {
  const _SplitCard({super.key, required this.swim});
  final SplitSwim swim;

  @override
  State<_SplitCard> createState() => _SplitCardState();
}

class _SplitCardState extends State<_SplitCard> {
  late int _length = widget.swim.splitLength ?? widget.swim.defaultSplitLength;
  late List<TextEditingController> _boxes = _makeBoxes();
  bool _changed = false;
  bool _saving = false;

  List<TextEditingController> _makeBoxes() {
    final n = splitCount(widget.swim.distance, _length);
    final saved = widget.swim.splitLength == _length
        ? widget.swim.splits
        : const <double?>[];
    return [
      for (var i = 0; i < n; i++)
        TextEditingController(
          text: i < saved.length && saved[i] != null
              ? secondsText(saved[i]!)
              : '',
        ),
    ];
  }

  @override
  void dispose() {
    for (final c in _boxes) {
      c.dispose();
    }
    super.dispose();
  }

  List<double?> get _times => [for (final c in _boxes) parseTypedTime(c.text)];

  bool get _badBox => _boxes.any(
    (c) => c.text.trim().isNotEmpty && parseTypedTime(c.text) == null,
  );

  void _setLength(int len) {
    if (len == _length) return;
    // Keep the final time when the split length changes.
    final fin = _boxes.isEmpty ? '' : _boxes.last.text;
    for (final c in _boxes) {
      c.dispose();
    }
    setState(() {
      _length = len;
      _boxes = _makeBoxes();
      if (_boxes.isNotEmpty && _boxes.last.text.isEmpty) _boxes.last.text = fin;
      _changed = true;
    });
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final times = _times;
    final problem = _badBox
        ? 'Type times like 32.15 or 1:05.32.'
        : checkSplits(times);
    if (problem != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final empty = times.every((t) => t == null);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_swim_splits',
        params: {
          'p_swim_id': widget.swim.id,
          'p_split_length': empty ? null : _length,
          'p_splits': empty ? null : times,
        },
      ),
      done: empty ? 'Splits cleared.' : 'Splits saved.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        _changed = false;
        widget.swim
          ..splitLength = empty ? null : _length
          ..splits = empty ? [] : times;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.swim;
    final theme = Theme.of(context);
    final laps = lapTimes(_times);
    final lengths = [
      for (final l in const [25, 50, 100])
        if (l <= s.distance || l == 25) l,
    ];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.swimmerName, style: theme.textTheme.titleSmall),
            Text(
              [
                '#${s.eventNumber} ${s.ageGroup} ${s.race}'.trim(),
                if (s.relayTeam != null) s.relayTeam!,
                'Heat ${s.heat ?? '-'}, Lane ${s.lane ?? '-'}',
                if (s.seed.isNotEmpty) 'Seed ${s.seed}',
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (lengths.length > 1)
              SegmentedButton<int>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity(horizontal: -2, vertical: -3),
                ),
                showSelectedIcon: false,
                segments: [
                  for (final l in lengths)
                    ButtonSegment(value: l, label: Text('Every $l m')),
                ],
                selected: {_length},
                onSelectionChanged: (v) => _setLength(v.first),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _boxes.length; i++)
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: _boxes[i],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: i == _boxes.length - 1
                            ? 'Final'
                            : '${(i + 1) * _length} m',
                        helperText: i > 0 && laps[i] != null
                            ? secondsText(laps[i]!)
                            : ' ',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() => _changed = true),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: !_changed || _saving ? null : _save,
                child: Text(!_changed && s.hasSplits ? 'Saved' : 'Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
