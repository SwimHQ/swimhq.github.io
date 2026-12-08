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
      _cell(c.label, colour: Color(c.headerColour), bold: true),
  ],
);

const _planText =
    'Plan: first 50 a little faster (the dive), then each 50 faster than '
    'the one before (negative splits). Goal columns are 1-5% faster than '
    'the best time. Effort columns are training speeds (90% effort is '
    'slower than race pace). 15 m times are estimates.';

const _zoneBorder = BorderSide(color: Color(0xFFBDBDBD), width: 0.5);

Widget _box(
  String text, {
  required double width,
  double? height,
  Color? colour,
  Color? textColour,
  bool bold = false,
  bool left = false,
  bool centre = false,
  double size = 13,
}) => Container(
  width: width,
  height: height,
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
  alignment: left
      ? Alignment.centerLeft
      : centre
      ? Alignment.center
      : Alignment.centerRight,
  decoration: BoxDecoration(
    color: colour,
    border: const Border(right: _zoneBorder, bottom: _zoneBorder),
  ),
  child: Text(
    text,
    textAlign: centre ? TextAlign.center : null,
    style: _numbers.copyWith(
      fontSize: size,
      color: textColour,
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
    ),
  ),
);

/// One combined zones table: [first] heads column A (Distance or
/// Swimmer); across the top each stroke with its colour zones under it.
/// With [baseLine], each stroke shows the time its zones come from.
Widget _zonesGrid(String first, List<ZoneRow> rows, {bool baseLine = false}) {
  final strokes = zoneStrokesIn(rows);
  const zoneW = 70.0;
  final firstW = baseLine ? 70.0 : 150.0;
  final strokeH = baseLine ? 44.0 : 30.0;
  const zoneH = 56.0;
  final groupW = zoneW * urbanchekZones.length;
  const navy = Color(0xFF0B1220);
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Container(
      decoration: const BoxDecoration(
        border: Border(top: _zoneBorder, left: _zoneBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _box(
                first,
                width: firstW,
                height: strokeH + zoneH,
                colour: const Color(0xFFEEF4FF),
                bold: true,
                left: true,
              ),
              for (final s in strokes)
                Column(
                  children: [
                    _box(
                      baseLine && rows.first.bases[s] != null
                          ? '${strokeName(s)}\n'
                                '${zoneBaseShort(rows.first.bases[s]!)}'
                          : strokeName(s),
                      width: groupW,
                      height: strokeH,
                      colour: navy,
                      textColour: Colors.white,
                      bold: true,
                      centre: true,
                    ),
                    Row(
                      children: [
                        for (final z in urbanchekZones)
                          _box(
                            '${z.percent}%\n(${z.energy})\n(${z.colour})',
                            width: zoneW,
                            height: zoneH,
                            colour: Color(z.argb),
                            bold: true,
                            centre: true,
                            size: 11,
                          ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
          for (final r in rows)
            Row(
              children: [
                _box(r.label, width: firstW, left: true, height: 30),
                for (final s in strokes)
                  if (r.bases[s] case final base?)
                    for (final z in urbanchekZones)
                      _box(
                        formatSwimTime(z.timeFor(base.per100Cs, r.metres)),
                        width: zoneW,
                        height: 30,
                      )
                  else
                    _box(
                      'No time',
                      width: groupW,
                      height: 30,
                      centre: true,
                      textColour: Colors.grey,
                    ),
              ],
            ),
        ],
      ),
    ),
  );
}

/// Goals by stroke: one table per stroke, distances down, best time,
/// goals and efforts across.
List<Widget> _goalsSection(
  BuildContext context,
  List<(String, List<SwimResult>)> strokes,
) => [
  if (strokes.isNotEmpty) ...[
    const Divider(height: 32),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Text(
        'Goals by stroke',
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ),
    for (final (stroke, bests) in strokes) ...[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Text(
          strokeName(stroke),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      _grid([
        _headerRow('Distance'),
        for (final best in bests)
          TableRow(
            children: [
              _cell('${best.event.distance} m', left: true),
              for (final c in paceColumns)
                _cell(
                  formatSwimTime(c.timeFrom(best.timeCs)),
                  bold: c.factor == 1,
                ),
            ],
          ),
      ]),
    ],
  ],
];

/// The Urbanchek colour zones: one table, distances down, strokes and
/// zones across.
List<Widget> _zonesSection(
  BuildContext context,
  Map<String, ZoneBase> bases,
) => [
  const Divider(height: 32),
  Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Text(
      'Urbanchek training zones',
      style: Theme.of(context).textTheme.titleMedium,
    ),
  ),
  if (bases.isEmpty)
    const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Text('No times in this course yet to work the zones out from.'),
    )
  else ...[
    _zonesGrid('Distance', swimmerZoneRows(bases), baseLine: true),
    const Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(zoneNote),
    ),
  ],
];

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
            PopupMenuButton<String>(
              tooltip: 'Print or save as PDF',
              icon: const Icon(Icons.print),
              onSelected: (v) => _print(
                context,
                v == 'zones'
                    ? swimmerZonesHtml(
                        swimmerName: widget.swimmer.fullName,
                        course: _course,
                        results: widget.results,
                      )
                    : swimmerPaceHtml(
                        swimmerName: widget.swimmer.fullName,
                        course: _course,
                        results: widget.results,
                        every: every,
                      ),
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'zones',
                  child: Text('Training sheet (zones + goals)'),
                ),
                PopupMenuItem(
                  value: 'splits',
                  child: Text('Race splits (every event)'),
                ),
              ],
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
          ..._goalsSection(context, goalsByStroke(widget.results, _course)),
          ..._zonesSection(context, zoneBases(widget.results, _course)),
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

  /// Showing Urbanchek zones instead of one event's race pace.
  bool _zones = false;
  int _zonePer = 100;

  /// One line per swimmer with each stroke's 400 pace, by name.
  List<ZoneRow> _zoneRows(List<SwimResult> all) => [
    for (final s in widget.swimmers)
      (
        label: s.listName,
        bases: zoneBases(all.where((r) => r.swimmerId == s.id), _course),
        metres: _zonePer,
      ),
  ];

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
                    _zones
                        ? groupZonesHtml(
                            groupName: widget.groupName,
                            course: _course,
                            rows: _zoneRows(all),
                            per: _zonePer,
                          )
                        : groupPaceHtml(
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

  Widget _modeToggle() => SegmentedButton<bool>(
    segments: const [
      ButtonSegment(value: false, label: Text('Race pace')),
      ButtonSegment(value: true, label: Text('Urbanchek zones')),
    ],
    selected: {_zones},
    onSelectionChanged: (v) => setState(() => _zones = v.first),
  );

  Widget _zonesBody(List<SwimResult> all) {
    final rows = _zoneRows(all);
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
              _modeToggle(),
              _courseToggle(_course, (c) => setState(() => _course = c)),
              DropdownButton<int>(
                value: _zonePer,
                items: [
                  for (final d in const [25, 50, 100, 200, 400])
                    DropdownMenuItem(value: d, child: Text('Per $d m')),
                ],
                onChanged: (v) => setState(() => _zonePer = v ?? 100),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (rows.every((r) => r.bases.isEmpty))
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('No times in this course yet.'),
          )
        else
          _zonesGrid('Swimmer', rows),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(zoneNote),
        ),
      ],
    );
  }

  Widget _body(List<SwimResult> all) {
    if (_zones) return _zonesBody(all);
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
              _modeToggle(),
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
