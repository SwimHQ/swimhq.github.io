import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../export/export.dart';
import '../logic.dart';
import '../models.dart';
import '../race_pace.dart';
import '../widgets/common.dart';

/// Opens the print window; says so when printing didn't work.
Future<void> _print(BuildContext context, String html) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await printHtml(html);
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Could not open printing. Please try again.'),
      ),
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

/// Text colour for a cell filled with [fill]: navy, because the fills are
/// the same light colours in dark mode (they match the printed sheets).
/// Cells with no fill use the normal text colour.
Color? _on(Color? fill) => fill == null ? null : BrandColors.navy;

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
          color: _on(colour),
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      if (under != null)
        Builder(
          builder: (context) => Text(
            under,
            style: _numbers.copyWith(
              fontSize: 11,
              color: BrandPalette.of(context).secondaryText,
            ),
          ),
        ),
    ],
  ),
);

/// An Excel-style grid that scrolls sideways on narrow phones.
Widget _grid(List<TableRow> rows) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: Builder(
    builder: (context) => Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: TableBorder.all(color: BrandPalette.of(context).borderStrong),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: rows,
    ),
  ),
);

TableRow _headerRow(String first, {bool fifteen = false, List<int>? cols}) =>
    TableRow(
      children: [
        _cell(first, colour: BrandColors.blueTint, bold: true, left: true),
        if (fifteen)
          _cell('15 m at PB', colour: BrandColors.blueTint, bold: true),
        for (final c in [for (final i in cols ?? allIndexes) paceColumns[i]])
          _cell(c.label, colour: Color(c.headerColour), bold: true),
      ],
    );

const _planText =
    'Plan: first 50 a little faster (the dive), then each 50 faster than '
    'the one before (negative splits). Goal columns are 1-5% faster than '
    'the best time. Effort columns are training speeds (90% effort is '
    'slower than race pace). 15 m times are estimates.';

BorderSide _zoneBorder(BuildContext context) =>
    BorderSide(color: BrandPalette.of(context).borderStrong, width: 0.5);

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
}) => Builder(
  builder: (context) => Container(
    width: width,
    height: height,
    padding: EdgeInsets.symmetric(horizontal: width < 64 ? 3 : 6, vertical: 4),
    alignment: left
        ? Alignment.centerLeft
        : centre
        ? Alignment.center
        : Alignment.centerRight,
    decoration: BoxDecoration(
      color: colour,
      border: Border(right: _zoneBorder(context), bottom: _zoneBorder(context)),
    ),
    child: Text(
      text,
      textAlign: centre ? TextAlign.center : null,
      style: _numbers.copyWith(
        fontSize: size,
        color: textColour ?? _on(colour),
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      ),
    ),
  ),
);

/// One combined zones table: [first] heads column A (Distance or
/// Swimmer); across the top each stroke with its [zones] under it. A
/// blank cell means no best time in that stroke and distance.
Widget _zonesGrid(String first, List<ZoneRow> rows, List<PaceZone> zones) =>
    LayoutBuilder(
      builder: (context, box) => _zonesGridSized(
        first,
        rows,
        zones,
        box.maxWidth.isFinite ? box.maxWidth - 32 : double.infinity,
      ),
    );

/// The zones table made to fit [avail] wide: zone columns shrink from 70
/// down to 52; if that's still too wide, a big screen (scale 60% or more)
/// shrinks the whole table to fit, and phones scroll sideways.
Widget _zonesGridSized(
  String first,
  List<ZoneRow> rows,
  List<PaceZone> zones,
  double avail,
) {
  final strokes = zoneStrokesIn(rows);
  final n = strokes.length * zones.length;
  final firstW = first == 'Distance' ? 70.0 : 140.0;
  const minZoneW = 52.0;
  final fitW = n == 0 ? 70.0 : (avail - firstW) / n;
  final zoneW = fitW.clamp(minZoneW, 70.0).floorToDouble();
  final tableW = firstW + n * zoneW + 1;
  const rowH = 30.0;
  final groupW = zoneW * zones.length;
  final small = zoneW < 64;
  final table = _zonesTable(
    first,
    rows,
    zones,
    strokes,
    firstW,
    zoneW,
    groupW,
    rowH,
    small,
  );
  final pad = const EdgeInsets.symmetric(horizontal: 16);
  if (tableW <= avail) return Padding(padding: pad, child: table);
  if (avail / tableW >= 0.6) {
    return Padding(
      padding: pad,
      child: SizedBox(
        width: avail,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topLeft,
          child: table,
        ),
      ),
    );
  }
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: pad,
    child: table,
  );
}

Widget _zonesTable(
  String first,
  List<ZoneRow> rows,
  List<PaceZone> zones,
  List<String> strokes,
  double firstW,
  double zoneW,
  double groupW,
  double rowH,
  bool small,
) {
  return Align(
    alignment: Alignment.topLeft,
    child: Builder(
      builder: (context) => Container(
        decoration: BoxDecoration(
          border: Border(top: _zoneBorder(context), left: _zoneBorder(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _box(
                  first,
                  width: firstW,
                  height: rowH * 2,
                  colour: BrandColors.blueTint,
                  bold: true,
                  left: true,
                ),
                for (final s in strokes)
                  Column(
                    children: [
                      _box(
                        strokeName(s),
                        width: groupW,
                        height: rowH,
                        colour: BrandColors.navy,
                        textColour: BrandColors.white,
                        bold: true,
                        centre: true,
                      ),
                      Row(
                        children: [
                          for (final z in zones)
                            _box(
                              z.heading,
                              width: zoneW,
                              height: rowH,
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
                  _box(r.label, width: firstW, left: true, height: rowH),
                  for (final s in strokes)
                    for (final z in zones)
                      _box(
                        switch (z.cell(r, s)) {
                          final t? => zoneTime(t),
                          null => '',
                        },
                        width: zoneW,
                        height: rowH,
                        size: small ? 12 : 13,
                      ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

/// Urbanchek colours or the traditional energy zones.
Widget _zoneSystemToggle(bool energy, ValueChanged<bool> onChanged) =>
    SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: false, label: Text('Urbanchek')),
        ButtonSegment(value: true, label: Text('Energy zones')),
      ],
      selected: {energy},
      onSelectionChanged: (v) => onChanged(v.first),
    );

/// A dropdown that sets which goal (or effort) column shows: all of
/// them, one, or none.
Widget _columnDropdown(
  String label,
  int value,
  String allText,
  List<int> choices,
  ValueChanged<int> onChanged,
) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Text('$label: '),
    DropdownButton<int>(
      value: value,
      onChanged: (v) => onChanged(v ?? allColumns),
      items: [
        DropdownMenuItem(value: allColumns, child: Text(allText)),
        for (final i in choices)
          DropdownMenuItem(value: i, child: Text(paceColumns[i].label)),
        const DropdownMenuItem(value: noColumns, child: Text('None')),
      ],
    ),
  ],
);

/// One stroke's goals table: distances down, best time, goals and
/// efforts across; under each race its splits every [every] m.
Widget _goalsTable(
  BuildContext context,
  List<SwimResult> bests,
  int every,
  List<int> cols,
) => _grid([
  _headerRow('Distance', cols: cols),
  for (final best in bests)
    for (final r in goalRows(best, every))
      TableRow(
        decoration: r.race
            ? BoxDecoration(color: BrandPalette.of(context).surfaceMuted)
            : null,
        children: [
          _cell(r.race ? r.label : '   ${r.label}', left: true, bold: r.race),
          for (final c in cols)
            _cell(
              formatSwimTime(r.times[c]),
              bold: r.race,
              under: r.totals == null || r.totals![c] == r.times[c]
                  ? null
                  : formatSwimTime(r.totals![c]),
            ),
        ],
      ),
]);

/// Loads the swimmer's times, then shows their [RacePaceScreen]. It opens
/// on long course, unless they only have short course times.
class LoadRacePaceScreen extends StatefulWidget {
  const LoadRacePaceScreen({super.key, required this.swimmer, this.loader});
  final Swimmer swimmer;

  /// For tests: used instead of reading the database.
  final Future<List<SwimResult>> Function()? loader;

  @override
  State<LoadRacePaceScreen> createState() => _LoadRacePaceScreenState();
}

class _LoadRacePaceScreenState extends State<LoadRacePaceScreen> {
  late Future<List<SwimResult>> _results = _load();

  Future<List<SwimResult>> _load() async {
    final loader = widget.loader;
    if (loader != null) return loader();
    final rows = await db
        .from('swim_results')
        .select(swimResultColumns)
        .eq('swimmer_id', widget.swimmer.id);
    return [for (final r in rows) SwimResult.fromRow(r)];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SwimResult>>(
    future: _results,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final results = snapshot.data;
      if (loading || results == null) {
        return Scaffold(
          appBar: AppBar(
            title: Text('Race pace: ${widget.swimmer.fullName}'),
            actions: const [TopBarEnd()],
          ),
          body: LoadState(
            error: loading ? null : snapshot.error,
            onRetry: () => setState(() {
              _results = _load();
            }),
          ),
        );
      }
      final shortOnly =
          results.isNotEmpty && results.every((r) => r.course == 'scm');
      return RacePaceScreen(
        swimmer: widget.swimmer,
        results: results,
        course: shortOnly ? 'scm' : 'lcm',
      );
    },
  );
}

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

  /// Goals, which the screen opens on, or Race pace (Urbanchek zones).
  bool _goals = true;

  /// The stroke shown in Goals.
  String? _stroke;

  /// Goal splits every 25 m or every 50 m.
  int _every = 50;

  /// Energy zones (REC…SP3) instead of Urbanchek colours.
  bool _energy = false;

  /// The goal and effort columns picked in the Goals dropdowns.
  int _goal = allColumns;
  int _effort = allColumns;

  List<int> get _cols => shownColumns(goal: _goal, effort: _effort);

  @override
  Widget build(BuildContext context) {
    final goals = goalsByStroke(widget.results, _course);
    final zones = _energy ? energyZones : urbanchekZones;
    final strokes = [for (final g in goals) g.$1];
    if (_stroke == null || !strokes.contains(_stroke)) {
      _stroke = strokes.isEmpty ? null : strokes.first;
    }
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: Text('Race pace: ${widget.swimmer.fullName}'),
        actions: [
          if (goals.isNotEmpty)
            IconButton(
              tooltip: 'Print or save as PDF',
              icon: const Icon(Icons.print),
              onPressed: () => _print(
                context,
                swimmerZonesHtml(
                  swimmerName: widget.swimmer.fullName,
                  course: _course,
                  results: widget.results,
                  every: _every,
                  zones: zones,
                  columns: _cols,
                ),
              ),
            ),
          const TopBarEnd(),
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
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Race pace')),
                    ButtonSegment(value: true, label: Text('Goals')),
                  ],
                  selected: {_goals},
                  onSelectionChanged: (v) => setState(() => _goals = v.first),
                ),
                _courseToggle(_course, (c) => setState(() => _course = c)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (goals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'No best times in ${courseLabel(_course)} yet. The tables '
                'appear once there is a time.',
              ),
            )
          else if (!_goals) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Training zones', style: title),
                  _zoneSystemToggle(
                    _energy,
                    (v) => setState(() => _energy = v),
                  ),
                ],
              ),
            ),
            _zonesGrid(
              'Distance',
              swimmerZoneRows(widget.results, _course),
              zones,
            ),
          ] else ...[
            // One stroke at a time, like tabs.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final s in strokes)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(strokeName(s)),
                        selected: s == _stroke,
                        onSelected: (_) => setState(() => _stroke = s),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 25, label: Text('Splits by 25s')),
                      ButtonSegment(value: 50, label: Text('By 50s only')),
                    ],
                    selected: {_every},
                    onSelectionChanged: (v) => setState(() => _every = v.first),
                  ),
                  _columnDropdown(
                    'Goal',
                    _goal,
                    'All goals',
                    goalColumnChoices,
                    (v) => setState(() => _goal = v),
                  ),
                  _columnDropdown(
                    'Effort',
                    _effort,
                    'All efforts',
                    effortColumnChoices,
                    (v) => setState(() => _effort = v),
                  ),
                ],
              ),
            ),
            _goalsTable(
              context,
              goals.firstWhere((g) => g.$1 == _stroke).$2,
              _every,
              _cols,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                '$_planText Bold lines are the race; the lines under them are '
                'its planned splits, with the running total in grey.',
              ),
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

  /// Showing training zones instead of one event's race pace.
  bool _zones = false;
  int _zonePer = 100;

  /// Energy zones (REC…SP3) instead of Urbanchek colours.
  bool _energy = false;

  List<PaceZone> get _zoneSet => _energy ? energyZones : urbanchekZones;

  /// One line per swimmer with each stroke's best time over [_zonePer].
  List<ZoneRow> _zoneRows(List<SwimResult> all) => [
    for (final s in widget.swimmers)
      zoneRow(
        s.realListName,
        all.where((r) => r.swimmerId == s.id),
        _course,
        _zonePer,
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
                            zones: _zoneSet,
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
              const TopBarEnd(),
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
      ButtonSegment(value: true, label: Text('Training zones')),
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
              _zoneSystemToggle(_energy, (v) => setState(() => _energy = v)),
              DropdownButton<int>(
                value: _zonePer,
                items: [
                  for (final d in zoneDistances)
                    DropdownMenuItem(value: d, child: Text('$d m')),
                ],
                onChanged: (v) => setState(() => _zonePer = v ?? 100),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (zoneStrokesIn(rows).isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('No $_zonePer m times in this course yet.'),
          )
        else
          _zonesGrid('Swimmer', rows, _zoneSet),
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
