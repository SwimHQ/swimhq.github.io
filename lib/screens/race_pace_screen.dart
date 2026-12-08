import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../export/export.dart';
import '../logic.dart';
import '../models.dart';
import '../race_pace.dart';
import '../widgets/common.dart';

/// Shows "Save works in the web app" when printing isn't possible here.
void _print(BuildContext context, String html) {
  try {
    printHtml(html);
  } catch (_) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Printing works in the web app.')),
    );
  }
}

Widget _courseToggle(String course, ValueChanged<String> onChanged) =>
    SegmentedButton<String>(
      segments: [
        for (final c in courses)
          ButtonSegment(value: c, label: Text(courseShort(c))),
      ],
      selected: {course},
      onSelectionChanged: (s) => onChanged(s.first),
    );

Widget _eventPicker(
  List<SwimEvent> events,
  SwimEvent value,
  ValueChanged<SwimEvent> onChanged,
) => DropdownButton<SwimEvent>(
  value: value,
  items: [
    for (final e in events) DropdownMenuItem(value: e, child: Text(e.label)),
  ],
  onChanged: (e) {
    if (e != null) onChanged(e);
  },
);

/// The header cell colours: goals green, efforts orange (like the PDF).
Color? _headerColour(PaceColumn c) => c.isGoal
    ? const Color(0xFFE3F7EA)
    : c.isEffort
    ? const Color(0xFFFFF3DF)
    : const Color(0xFFEEF4FF);

const _numbers = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

Widget _cell(
  String text, {
  Color? colour,
  bool bold = false,
  String? under,
  bool left = false,
}) => Container(
  color: colour,
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
  alignment: left ? Alignment.centerLeft : Alignment.centerRight,
  child: Column(
    crossAxisAlignment: left
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        text,
        style: _numbers.copyWith(
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      if (under != null)
        Text(
          under,
          style: _numbers.copyWith(fontSize: 11, color: Colors.grey.shade600),
        ),
    ],
  ),
);

/// An Excel-style grid that scrolls sideways on narrow phones.
Widget _grid(List<TableRow> rows) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: Table(
    defaultColumnWidth: const IntrinsicColumnWidth(),
    border: TableBorder.all(color: Colors.grey.shade400),
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    children: rows,
  ),
);

TableRow _headerRow(String first, {bool fifteen = false}) => TableRow(
  children: [
    _cell(first, colour: const Color(0xFFEEF4FF), bold: true, left: true),
    if (fifteen)
      _cell('15 m at PB', colour: const Color(0xFFEEF4FF), bold: true),
    for (final c in paceColumns)
      _cell(c.label, colour: _headerColour(c), bold: true),
  ],
);

const _planText =
    'Plan: first 50 a little faster (the dive), then each 50 faster than '
    'the one before (negative splits). Goal columns are 1-5% faster than '
    'the best time. Effort columns are training speeds (90% effort is '
    'slower than race pace). 15 m times are estimates.';

/// A swimmer's race pace table, worked out from their best times.
/// Opens from the personal bests; [results] are the swimmer's swims, so
/// the table changes as soon as a new best time is added.
class RacePaceScreen extends StatefulWidget {
  const RacePaceScreen({
    super.key,
    required this.swimmer,
    required this.results,
    required this.course,
  });

  final Swimmer swimmer;
  final List<SwimResult> results;
  final String course;

  @override
  State<RacePaceScreen> createState() => _RacePaceScreenState();
}

class _RacePaceScreenState extends State<RacePaceScreen> {
  late String _course = widget.course;
  SwimEvent? _event;
  int _every = 50;

  @override
  Widget build(BuildContext context) {
    final bests = personalBests(widget.results, _course);
    final events = [for (final b in bests) b.event];
    if (_event == null || !events.contains(_event)) {
      _event = events.isEmpty ? null : events.first;
    }
    final event = _event;
    final best = event == null
        ? null
        : bests.firstWhere((b) => b.event == event);
    final choices = event == null ? const [25] : splitChoices(event.distance);
    final every = choices.contains(_every) ? _every : choices.last;

    return Scaffold(
      appBar: AppBar(
        title: Text('Race pace: ${widget.swimmer.fullName}'),
        actions: [
          if (bests.isNotEmpty)
            IconButton(
              tooltip: 'Print or save as PDF',
              icon: const Icon(Icons.print),
              onPressed: () => _print(
                context,
                swimmerPaceHtml(
                  swimmerName: widget.swimmer.fullName,
                  course: _course,
                  results: widget.results,
                  every: every,
                ),
              ),
            ),
          const ClubLogoBadge(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _courseToggle(_course, (c) => setState(() => _course = c)),
                if (event != null)
                  _eventPicker(
                    events,
                    event,
                    (e) => setState(() => _event = e),
                  ),
                if (choices.length > 1)
                  SegmentedButton<int>(
                    segments: [
                      for (final c in choices)
                        ButtonSegment(value: c, label: Text('Every $c m')),
                    ],
                    selected: {every},
                    onSelectionChanged: (s) => setState(() => _every = s.first),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (best == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No best times in ${courseLabel(_course)} yet. The pace '
                'table appears once there is a time.',
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Best time ${formatSwimTime(best.timeCs)} '
                '(${tidyMeetName(best.meetName)}, ${formatDate(best.date)})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            _grid([
              _headerRow('Split'),
              for (final row in paceTable(
                best.timeCs,
                best.event.distance,
                every,
              ))
                TableRow(
                  children: [
                    _cell(row.label, left: true),
                    for (var c = 0; c < paceColumns.length; c++)
                      _cell(
                        formatSwimTime(row.splits[c]),
                        bold: c == 0,
                        under:
                            row.totals == null ||
                                row.totals![c] == row.splits[c]
                            ? null
                            : formatSwimTime(row.totals![c]),
                      ),
                  ],
                ),
            ]),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Grey numbers under a split are the running total at that '
                'distance. Print saves every event in this course on '
                'one sheet.',
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_planText),
            ),
          ],
        ],
      ),
    );
  }
}

/// A coach's race pace sheet for a whole group in one event: one line per
/// swimmer with their best time, goals and training efforts. Print makes
/// one sheet for the group.
class GroupRacePaceScreen extends StatefulWidget {
  const GroupRacePaceScreen({
    super.key,
    required this.groupName,
    required this.swimmers,
  });

  final String groupName;
  final List<Swimmer> swimmers;

  @override
  State<GroupRacePaceScreen> createState() => _GroupRacePaceScreenState();
}

class _GroupRacePaceScreenState extends State<GroupRacePaceScreen> {
  late final Future<List<SwimResult>> _results = _load();
  String _course = 'lcm';
  SwimEvent _event = const SwimEvent('free', 50);
  int? _per;

  Future<List<SwimResult>> _load() async {
    final ids = [for (final s in widget.swimmers) s.id];
    if (ids.isEmpty) return const [];
    final rows = await selectAllRows(
      () => db
          .from('swim_results')
          .select(swimResultColumns)
          .inFilter('swimmer_id', ids)
          .order('id'),
    );
    return [for (final r in rows) SwimResult.fromRow(r)];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SwimResult>>(
      future: _results,
      builder: (context, snapshot) {
        final all = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: Text('Race pace: ${widget.groupName}'),
            actions: [
              if (all != null)
                IconButton(
                  tooltip: 'Print or save as PDF',
                  icon: const Icon(Icons.print),
                  onPressed: () => _print(
                    context,
                    groupPaceHtml(
                      groupName: widget.groupName,
                      course: _course,
                      event: _event,
                      lines: groupPaceLines(
                        widget.swimmers,
                        all,
                        _course,
                        _event,
                      ),
                      per: _modeFor(_event),
                    ),
                  ),
                ),
              const ClubLogoBadge(),
            ],
          ),
          body: all == null ? LoadState(error: snapshot.error) : _body(all),
        );
      },
    );
  }

  /// The chosen "show" mode, or race time when it doesn't fit the event.
  int? _modeFor(SwimEvent e) =>
      _per != null && _per! > e.distance ? null : _per;

  Widget _body(List<SwimResult> all) {
    final events = swimEvents(_course);
    if (!events.contains(_event)) _event = events.first;
    final d = _event.distance;
    final per = _modeFor(_event);
    final lines = groupPaceLines(widget.swimmers, all, _course, _event);
    final withTime = lines.where((l) => l.best != null).length;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _courseToggle(_course, (c) => setState(() => _course = c)),
              _eventPicker(events, _event, (e) => setState(() => _event = e)),
              DropdownButton<int?>(
                value: per,
                items: [
                  for (final (size, label) in groupSheetModes)
                    if (size == null || size <= d)
                      DropdownMenuItem(value: size, child: Text(label)),
                ],
                onChanged: (v) => setState(() => _per = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            '$withTime of ${lines.length} swimmers have a '
            '${_event.label} ${courseShort(_course)} time.',
          ),
        ),
        _grid([
          _headerRow('Swimmer', fifteen: hasFifteen(d)),
          for (final l in lines)
            TableRow(
              children: [
                _cell(l.name, left: true),
                if (hasFifteen(d))
                  _cell(
                    l.best == null
                        ? ''
                        : formatSwimTime(fifteenMetres(l.best!.timeCs, d)!),
                  ),
                for (final c in paceColumns)
                  _cell(
                    l.best == null
                        ? (c.factor == 1 ? 'No time' : '')
                        : formatSwimTime(
                            groupSheetTime(c.timeFrom(l.best!.timeCs), d, per)!,
                          ),
                    bold: c.factor == 1,
                  ),
              ],
            ),
        ]),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            '$_planText Tap a swimmer\'s Race pace (on their page) for '
            'their 25/50/100 splits.',
          ),
        ),
      ],
    );
  }
}
