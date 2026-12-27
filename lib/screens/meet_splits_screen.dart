import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../settings/settings_button.dart';
import '../export/export.dart';
import '../logic.dart';
import '../meet_splits.dart';
import '../models.dart';
import '../widgets/common.dart';

/// Coach tools > Ongoing meet: opens the meet happening today (with an
/// uploaded meet program), or lets the coach pick one.
class OngoingMeetScreen extends StatefulWidget {
  const OngoingMeetScreen({super.key, required this.club});
  final Membership club;

  @override
  State<OngoingMeetScreen> createState() => _OngoingMeetScreenState();
}

class _OngoingMeetScreenState extends State<OngoingMeetScreen> {
  late Future<List<ClubEvent>> _meets = _load();
  bool _opened = false;
  bool _showFinished = false;

  /// Meets a coach marked as finished: left off the list.
  final Set<String> _finished = {};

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
    _finished
      ..clear()
      ..addAll([
        for (final r in rows)
          if (r['meet_finished_at'] != null) r['id'] as String,
      ]);
    if (meets.isEmpty) return meets;
    final withSwims = await db
        .from('event_files')
        .select('event_id')
        .eq('kind', 'program')
        .inFilter('event_id', [for (final m in meets) m.id]);
    final ids = {for (final r in withSwims) r['event_id'] as String};
    final list = [
      for (final m in meets)
        if (ids.contains(m.id)) m,
    ];
    // Straight into the meet when exactly one is on today.
    final today = _todays([
      for (final m in list)
        if (!_finished.contains(m.id)) m,
    ]);
    if (today.length == 1 && !_opened && mounted) {
      _opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(today.first, replace: true);
      });
    }
    return list;
  }

  static List<ClubEvent> _todays(List<ClubEvent> meets) {
    final today = dateOnly();
    return [
      for (final m in meets)
        if (!today.isBefore(m.startDate) && !today.isAfter(m.endDate)) m,
    ];
  }

  void _open(ClubEvent m, {bool replace = false}) {
    final route = MaterialPageRoute<void>(
      builder: (_) => MeetSplitsScreen(club: widget.club, meet: m),
    );
    if (replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  Future<void> _setFinished(ClubEvent m, bool finished) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_meet_finished',
        params: {'p_event_id': m.id, 'p_finished': finished},
      ),
      done: finished
          ? '${m.title} marked as finished.'
          : '${m.title} is back on the list.',
    );
    if (ok && mounted) {
      setState(() => finished ? _finished.add(m.id) : _finished.remove(m.id));
    }
  }

  Widget _tile(ClubEvent m) {
    final done = _finished.contains(m.id);
    return ListTile(
      leading: Icon(done ? Icons.flag : Icons.pool),
      title: Text(m.title),
      subtitle: Text(done ? '${eventWhen(m)} · Finished' : eventWhen(m)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          done
              ? TextButton(
                  onPressed: () => _setFinished(m, false),
                  child: const Text('Reopen'),
                )
              : MediaQuery.sizeOf(context).width < 520
              ? IconButton(
                  tooltip: 'Mark as finished',
                  onPressed: () => _setFinished(m, true),
                  icon: const Icon(Icons.flag_outlined),
                )
              : TextButton.icon(
                  onPressed: () => _setFinished(m, true),
                  icon: const Icon(Icons.flag_outlined, size: 18),
                  label: const Text('Mark as finished'),
                ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () => _open(m),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ongoing meet'),
        actions: const [TopBarEnd()],
      ),
      body: FutureBuilder<List<ClubEvent>>(
        future: _meets,
        builder: (context, snap) {
          var meets = snap.data;
          if (meets == null) {
            return LoadState(
              error: snap.error,
              onRetry: () => setState(() => _meets = _load()),
            );
          }
          final finished = [
            for (final m in meets)
              if (_finished.contains(m.id)) m,
          ];
          final finishedButton = finished.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _showFinished = !_showFinished),
                    child: Text(
                      _showFinished
                          ? 'Hide finished meets'
                          : 'Show finished meets (${finished.length})',
                    ),
                  ),
                );
          meets = [
            for (final m in meets)
              if (_showFinished || !_finished.contains(m.id)) m,
          ];
          if (meets.isEmpty && finished.isNotEmpty) {
            return PageWidth(
              child: ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text('No ongoing meets. All meets are finished.'),
                  ),
                  finishedButton,
                ],
              ),
            );
          }
          if (meets.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No meets with a meet program yet. Open the meet on the Team '
                'Calendar, tag the swimmers going and tap "Upload meet '
                'program". Their events then show here, ready for splits.',
              ),
            );
          }
          final today = _todays(meets);
          final others = [
            for (final m in meets)
              if (!today.contains(m)) m,
          ];
          return PageWidth(
            child: ListView(
              children: [
                if (today.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text('No meet today. Pick a meet:'),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text('Today', style: theme.textTheme.titleMedium),
                  ),
                  for (final m in today) _tile(m),
                  if (others.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Text(
                        'Other meets',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                ],
                for (final m in others) _tile(m),
                finishedButton,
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
            'id, swimmer_id, event_number, age_group, race, heat, lane, seed, session, '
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
              const TopBarEnd(),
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
    // One row per swimmer, A-Z by last name.
    final bySwimmer = <String, List<SplitSwim>>{};
    for (final s in swims) {
      bySwimmer
          .putIfAbsent(
            s.swimmerId.isEmpty ? s.swimmerName : s.swimmerId,
            () => [],
          )
          .add(s);
    }
    final groups = bySwimmer.values.toList()
      ..sort((a, b) {
        final c = a.first.lastName.toLowerCase().compareTo(
          b.first.lastName.toLowerCase(),
        );
        return c != 0 ? c : a.first.swimmerName.compareTo(b.first.swimmerName);
      });
    final q = _search.trim().toLowerCase();
    final shown = [
      for (final g in groups)
        if (q.isEmpty || g.first.swimmerName.toLowerCase().contains(q)) g,
    ];
    final theme = Theme.of(context);
    return PageWidth(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Find a swimmer',
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
          const SizedBox(height: 8),
          for (final g in shown)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              child: ListTile(
                title: Text(_listName(g.first)),
                subtitle: Text(
                  [for (final s in g) '#${s.eventNumber} ${s.race}'.trim()]
                      .join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                trailing: _doneBadge(context, g),
                onTap: () async {
                  await showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (_) => _SwimmerSplitsSheet(swims: g),
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
        ],
      ),
    );
  }

  /// "Cruz, Ana" from "Ana Cruz" and the last name.
  static String _listName(SplitSwim s) {
    final last = s.lastName.trim();
    if (last.isEmpty || !s.swimmerName.endsWith(last)) return s.swimmerName;
    final first = s.swimmerName
        .substring(0, s.swimmerName.length - last.length)
        .trim();
    return first.isEmpty ? last : '$last, $first';
  }

  static Widget _doneBadge(BuildContext context, List<SplitSwim> g) {
    final done = g.where((s) => s.hasSplits).length;
    return Text(
      '$done/${g.length}',
      style: TextStyle(
        color: done == g.length
            ? BrandPalette.of(context).success
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// One swimmer's events at the meet: pick an event, type its splits in
/// one box, Save.
class _SwimmerSplitsSheet extends StatefulWidget {
  const _SwimmerSplitsSheet({required this.swims});
  final List<SplitSwim> swims;

  @override
  State<_SwimmerSplitsSheet> createState() => _SwimmerSplitsSheetState();
}

class _SwimmerSplitsSheetState extends State<_SwimmerSplitsSheet> {
  late SplitSwim _swim = widget.swims.firstWhere(
    (s) => !s.hasSplits,
    orElse: () => widget.swims.first,
  );
  late int _length;
  List<TextEditingController> _splits = [];
  final _final = TextEditingController();
  bool _saving = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _pick(_swim);
  }

  @override
  void dispose() {
    for (final c in _splits) {
      c.dispose();
    }
    _final.dispose();
    super.dispose();
  }

  /// One box per split before the finish (e.g. 25 m for a 50).
  void _makeBoxes(List<double?> saved) {
    for (final c in _splits) {
      c.dispose();
    }
    final n = splitCount(_swim.distance, _length) - 1;
    _splits = [
      for (var i = 0; i < n; i++)
        TextEditingController(
          text: i < saved.length - 1 && saved[i] != null
              ? secondsText(saved[i]!)
              : '',
        ),
    ];
  }

  void _pick(SplitSwim s) {
    _swim = s;
    final choices = splitChoices(s.distance);
    final saved = s.splitLength;
    _length = saved != null && choices.contains(saved)
        ? saved
        : (choices.contains(s.defaultSplitLength)
              ? s.defaultSplitLength
              : choices.first);
    _makeBoxes(saved == _length ? s.splits : const []);
    _final.text = s.finalTime == null ? '' : secondsText(s.finalTime!);
    _note = null;
  }

  void _setLength(int len) {
    _length = len;
    _makeBoxes(_swim.splitLength == len ? _swim.splits : const []);
    _note = null;
  }

  ({List<double?> times, String? problem}) _read() =>
      readSplitBoxes([for (final c in _splits) c.text], _final.text);

  Future<void> _save() async {
    final read = _read();
    if (read.problem != null) {
      setState(() => _note = read.problem);
      return;
    }
    final empty = read.times.isEmpty;
    setState(() {
      _saving = true;
      _note = null;
    });
    final swim = _swim;
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_swim_splits',
        params: {
          'p_swim_id': swim.id,
          'p_split_length': empty ? null : _length,
          'p_splits': empty ? null : read.times,
        },
      ),
      done: empty ? 'Splits cleared.' : 'Splits saved.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        swim
          ..splitLength = empty ? null : _length
          ..splits = empty ? [] : read.times;
        // Move on to the next event without splits.
        final next = widget.swims.where((s) => !s.hasSplits).firstOrNull;
        if (!empty && next != null) _pick(next);
      }
    });
  }

  Widget _timeBox(
    TextEditingController c,
    String label,
    String? lap, {
    bool last = false,
    bool first = false,
  }) => SizedBox(
    width: 100,
    child: TextField(
      controller: c,
      autofocus: first,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      decoration: InputDecoration(
        isDense: true,
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: lap ?? ' ',
      ),
      onChanged: (_) => setState(() => _note = null),
      onSubmitted: last ? (_) => _save() : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _swim;
    final choices = splitChoices(s.distance);
    // Lap times under each box while typing.
    final typed = [
      for (final c in [..._splits, _final]) parseTypedTime(c.text),
    ];
    final laps = lapTimes(typed);
    String? lapText(int i) =>
        i > 0 && laps[i] != null && laps[i]! > 0 ? secondsText(laps[i]!) : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.swimmerName, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in widget.swims)
                  ChoiceChip(
                    avatar: e.hasSplits
                        ? Icon(
                            Icons.check,
                            size: 16,
                            color: BrandPalette.of(context).success,
                          )
                        : null,
                    label: Text('#${e.eventNumber} ${e.race}'.trim()),
                    selected: identical(e, s),
                    onSelected: (_) => setState(() => _pick(e)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              [
                '${s.ageGroup} ${s.race}'.trim(),
                if (s.relayTeam != null) s.relayTeam!,
                'Heat ${s.heat ?? '-'}, Lane ${s.lane ?? '-'}',
                if (s.seed.isNotEmpty) 'Seed ${s.seed}',
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            if (choices.length > 1) ...[
              const SizedBox(height: 10),
              SegmentedButton<int>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity(horizontal: -2, vertical: -3),
                ),
                showSelectedIcon: false,
                segments: [
                  for (final l in choices)
                    ButtonSegment(value: l, label: Text('$l m splits')),
                ],
                selected: {_length},
                onSelectionChanged: (v) => setState(() => _setLength(v.first)),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Splits (time from the start)',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < _splits.length; i++)
                  _timeBox(
                    _splits[i],
                    '${(i + 1) * _length} m',
                    lapText(i),
                    first: i == 0,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text('Final time', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            _timeBox(
              _final,
              'Final',
              lapText(_splits.length),
              last: true,
              first: _splits.isEmpty,
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _note!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Leave a split blank if you missed it.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
