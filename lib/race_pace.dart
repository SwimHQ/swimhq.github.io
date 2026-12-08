import 'export/export.dart' show htmlEscape;
import 'logic.dart';
import 'models.dart';

/// Race pace: target times and splits worked out from a best time.
///
/// The race plan: the first 50 is a little faster (the dive), then every
/// 50 after it is a little faster than the one before (negative splits).
/// These are planning guides, not exact physics.

/// One column of the pace table: a goal (1-5% faster than the best time)
/// or a training effort (80-95% of race speed).
class PaceColumn {
  const PaceColumn(this.label, this.factor, {this.headerColour = 0xFFEEF4FF});

  /// "Goal -2%", "Effort 90%", "Best time".
  final String label;

  /// Multiply the best time by this to get the column's time.
  final double factor;

  /// The header's background (ARGB): blue-grey for the best time, green
  /// for goals, orange for efforts.
  final int headerColour;

  bool get isGoal => factor < 1;
  bool get isEffort => factor > 1;

  /// The header colour for HTML: "#rrggbb".
  String get headerCss =>
      '#${(headerColour & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// This column's whole-race time from a best time, in hundredths.
  int timeFrom(int bestCs) => (bestCs * factor).round();
}

const _goalColour = 0xFFE3F7EA;
const _effortColour = 0xFFFFF3DF;

/// Best time, the goal columns (1% to 5% faster) and the training effort
/// columns (95% down to 80% effort, i.e. slower).
const paceColumns = <PaceColumn>[
  PaceColumn('Best time', 1),
  PaceColumn('Goal -1%', 0.99, headerColour: _goalColour),
  PaceColumn('Goal -2%', 0.98, headerColour: _goalColour),
  PaceColumn('Goal -3%', 0.97, headerColour: _goalColour),
  PaceColumn('Goal -4%', 0.96, headerColour: _goalColour),
  PaceColumn('Goal -5%', 0.95, headerColour: _goalColour),
  PaceColumn('Effort 95%', 100 / 95, headerColour: _effortColour),
  PaceColumn('Effort 90%', 100 / 90, headerColour: _effortColour),
  PaceColumn('Effort 85%', 100 / 85, headerColour: _effortColour),
  PaceColumn('Effort 80%', 100 / 80, headerColour: _effortColour),
];

/// How much quicker the first 50 is than the rest (the dive).
const _firstFiftyFactor = 0.95;

/// From the 2nd 50 to the last 50 the pace speeds up by this much in all.
const _negativeSpread = 0.02;

/// The share of each 50 swum in its first 25: the first 25 of the race has
/// the dive; later 25s have a push-off.
const _firstTwentyFiveShare = 0.47;
const _laterTwentyFiveShare = 0.49;

/// The 15 m time as a share of the first 25 of the race.
const _fifteenShareOfFirst25 = 0.55;

/// Events with a 15 m time on the sheet.
bool hasFifteen(int distance) => distance == 50 || distance == 100;

/// The planned time for every 25 of a race of [distance] metres swum in
/// [totalCs] hundredths. The 25s always add up to [totalCs] exactly.
List<int> splitsPer25(int totalCs, int distance) {
  final fifties = distance ~/ 50;
  if (fifties < 1) return [totalCs];
  final weights = <double>[];
  for (var i = 0; i < fifties; i++) {
    double w;
    if (fifties == 1) {
      w = 1;
    } else if (i == 0) {
      w = _firstFiftyFactor;
    } else {
      // The 2nd 50 is the slowest, the last 50 the fastest.
      final rest = fifties - 1;
      final pos = rest == 1 ? 0.5 : (i - 1) / (rest - 1);
      w = 1 + _negativeSpread / 2 - _negativeSpread * pos;
    }
    final first = i == 0 ? _firstTwentyFiveShare : _laterTwentyFiveShare;
    weights
      ..add(w * first)
      ..add(w * (1 - first));
  }
  final sum = weights.fold<double>(0, (a, b) => a + b);
  // Round the running totals, then take differences, so nothing is lost
  // to rounding.
  final splits = <int>[];
  var running = 0.0;
  var prev = 0;
  for (final w in weights) {
    running += w;
    final at = (totalCs * running / sum).round();
    splits.add(at - prev);
    prev = at;
  }
  return splits;
}

/// [splitsPer25] joined into splits of [every] metres (25, 50 or 100).
/// A last part shorter than [every] stays as it is.
List<int> splitsEvery(int totalCs, int distance, int every) {
  final per25 = splitsPer25(totalCs, distance);
  final n = (every ~/ 25).clamp(1, per25.length);
  return [
    for (var i = 0; i < per25.length; i += n)
      per25.sublist(i, (i + n).clamp(0, per25.length)).fold(0, (a, b) => a + b),
  ];
}

/// The estimated time to 15 m for a 50 or 100, or null for longer races.
int? fifteenMetres(int totalCs, int distance) {
  if (!hasFifteen(distance)) return null;
  return (splitsPer25(totalCs, distance).first * _fifteenShareOfFirst25)
      .round();
}

/// The split sizes that make sense for a race: 25s and 50s always (except
/// 50s for a 50), 100s from the 200 up.
List<int> splitChoices(int distance) => [
  25,
  if (distance > 50) 50,
  if (distance >= 200) 100,
];

/// One row of a swimmer's pace table: "15 m", "50 m"…, with a time per
/// column ([paceColumns] order) and the running total (null for 15 m).
class PaceRow {
  PaceRow(this.label, this.splits, this.totals);
  final String label;
  final List<int> splits;
  final List<int>? totals;
}

/// A swimmer's pace table for one event: an optional 15 m row, then one
/// row per split of [every] metres (labelled by the distance at its end).
List<PaceRow> paceTable(int bestCs, int distance, int every) {
  final times = [for (final c in paceColumns) c.timeFrom(bestCs)];
  final perColumn = [for (final t in times) splitsEvery(t, distance, every)];
  final rows = <PaceRow>[];
  if (hasFifteen(distance)) {
    rows.add(
      PaceRow('15 m', [
        for (final t in times) fifteenMetres(t, distance)!,
      ], null),
    );
  }
  final count = perColumn.first.length;
  final running = List.filled(times.length, 0);
  for (var i = 0; i < count; i++) {
    for (var c = 0; c < times.length; c++) {
      running[c] += perColumn[c][i];
    }
    final end = ((i + 1) * every).clamp(0, distance);
    rows.add(
      PaceRow('$end m', [for (final s in perColumn) s[i]], [...running]),
    );
  }
  return rows;
}

/// What a group sheet shows in each cell: the race time, or the average
/// time per 25/50/100 at that pace.
const groupSheetModes = <(int?, String)>[
  (null, 'Race time'),
  (100, 'Average per 100'),
  (50, 'Average per 50'),
  (25, 'Average per 25'),
];

/// A time for the group sheet: the whole race, or the average per [per]
/// metres (null when [per] is longer than the race).
int? groupSheetTime(int raceCs, int distance, int? per) {
  if (per == null) return raceCs;
  if (per > distance) return null;
  return (raceCs * per / distance).round();
}

/// The events in [course] that a swimmer (with [results]) has a best time
/// in, in the usual order.
List<SwimEvent> paceEvents(Iterable<SwimResult> results, String course) => [
  for (final r in personalBests(results, course)) r.event,
];

/// One swimmer's line on a group sheet: name and best time (null if they
/// have no time in the event).
typedef GroupPaceLine = ({String name, SwimResult? best});

/// The group sheet's lines for one event: swimmers with a best time first
/// (fastest first), then the rest by name.
List<GroupPaceLine> groupPaceLines(
  Iterable<Swimmer> swimmers,
  Iterable<SwimResult> results,
  String course,
  SwimEvent event,
) {
  final byId = <String, SwimResult>{};
  for (final r in results) {
    if (r.course != course || r.event != event) continue;
    final b = byId[r.swimmerId];
    if (b == null || r.timeCs < b.timeCs) byId[r.swimmerId] = r;
  }
  final lines = [
    for (final s in swimmers) (name: s.listName, best: byId[s.id]),
  ];
  lines.sort((a, b) {
    if (a.best == null && b.best == null) return 0;
    if (a.best == null) return 1;
    if (b.best == null) return -1;
    return a.best!.timeCs.compareTo(b.best!.timeCs);
  });
  return lines;
}

const _sheetStyle =
    '@page{size:A4 landscape;margin:12mm}'
    'body{font-family:Arial,sans-serif;margin:16px;color:#0B1220;'
    '-webkit-print-color-adjust:exact;print-color-adjust:exact}'
    'h1{font-size:18px;margin:0 0 4px}h2{font-size:14px;margin:18px 0 6px}'
    'p{margin:0 0 10px;color:#555;font-size:12px}'
    'table{border-collapse:collapse;font-size:11px;margin-bottom:8px}'
    'th,td{border:1px solid #bbb;padding:4px 6px;text-align:right;'
    'white-space:nowrap}'
    'th:first-child,td:first-child{text-align:left}'
    'th{background:#eef4ff}td.pb{font-weight:bold}'
    'small{color:#777}.event{break-inside:avoid}';

String _headerCells() => [
  for (final c in paceColumns)
    '<th style="background:${c.headerCss}">'
        '${htmlEscape(c.label)}</th>',
].join();

const _planNote =
    'Plan: first 50 a little faster (dive), then each 50 faster than the '
    'one before (negative splits). Goal = that much faster than the best '
    'time. Effort = training speed (90% effort is slower than race pace). '
    '15 m times are estimates.';

/// A printable group sheet for one event: one line per swimmer, with
/// their best time, goals and training efforts (race time or average per
/// [per] metres).
String groupPaceHtml({
  required String groupName,
  required String course,
  required SwimEvent event,
  required List<GroupPaceLine> lines,
  required int? per,
}) {
  final mode = groupSheetModes.firstWhere((m) => m.$1 == per).$2;
  final d = event.distance;
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write(
      '<title>${htmlEscape('Race pace - $groupName - ${event.label}')}'
      '</title>',
    )
    ..write('<style>$_sheetStyle</style></head><body>')
    ..write(
      '<h1>${htmlEscape('$groupName: ${event.label} '
      '${courseShort(course)}')}</h1>',
    )
    ..write(
      '<p>${htmlEscape('$mode · made ${formatDate(DateTime.now())}')}<br>'
      '${htmlEscape(_planNote)}</p>',
    )
    ..write('<table><tr><th>Swimmer</th>');
  if (hasFifteen(d)) b.write('<th>15 m at PB</th>');
  b
    ..write(_headerCells())
    ..write('</tr>');
  for (final l in lines) {
    b.write('<tr><td>${htmlEscape(l.name)}</td>');
    final best = l.best;
    if (best == null) {
      final span = paceColumns.length + (hasFifteen(d) ? 1 : 0);
      b.write(
        '<td colspan="$span" style="text-align:left;color:#777">'
        'No time yet</td></tr>',
      );
      continue;
    }
    if (hasFifteen(d)) {
      b.write('<td>${formatSwimTime(fifteenMetres(best.timeCs, d)!)}</td>');
    }
    for (final c in paceColumns) {
      final t = groupSheetTime(c.timeFrom(best.timeCs), d, per);
      b.write(
        '<td${c.factor == 1 ? ' class="pb"' : ''}>'
        '${t == null ? '' : formatSwimTime(t)}</td>',
      );
    }
    b.write('</tr>');
  }
  b.write('</table></body></html>');
  return b.toString();
}

/// One Urbanchek colour zone. Paces come from the swimmer's distance
/// pace: the average per 100 of their best 400 Free (the metric version
/// of the 500 the colour charts use). [timeFactor] is how much slower
/// (more than 1) or faster (less than 1) than that pace the zone swims.
class UrbanchekZone {
  const UrbanchekZone(this.colour, this.energy, this.timeFactor, this.argb);

  /// "RED".
  final String colour;

  /// "EN2".
  final String energy;
  final double timeFactor;
  final int argb;

  /// The zone's speed as a share of 400 pace, as a whole percent.
  int get percent => (100 / timeFactor).round();

  /// "96% (EN2)(RED)".
  String get label => '$percent% ($energy)($colour)';

  /// "White", "Red": the column heading.
  String get name => colour[0] + colour.substring(1).toLowerCase();

  String get css => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// The zone's time for [metres] from a pace per 100 (hundredths).
  int timeFor(int per100Cs, int metres) =>
      (per100Cs * metres / 100 * timeFactor).round();
}

/// Urbanchek's colour zones, easiest first. The paces follow the colour
/// charts built from a best 500/400 (Stanford distance chart): White
/// about 10% slower than 400 pace, Purple about 2.5% faster. Labels: Pink
/// EN1 (aerobic), Red EN2 (threshold), Blue EN3 (VO2 max), Purple SP1.
/// Green (SP2, lactate) is about 200 race pace.
const urbanchekZones = <UrbanchekZone>[
  UrbanchekZone('WHITE', 'REC', 1.102, 0xFFF7F7F7),
  UrbanchekZone('PINK', 'EN1', 1.067, 0xFFFFE0EC),
  UrbanchekZone('RED', 'EN2', 1.047, 0xFFFFD4D4),
  UrbanchekZone('BLUE', 'EN3', 1.017, 0xFFD3E4FF),
  UrbanchekZone('PURPLE', 'SP1', 0.976, 0xFFE6D5FA),
  UrbanchekZone('GREEN', 'SP2', 0.955, 0xFFD6F5DD),
];

/// The distances the zones table shows.
const zoneDistances = [50, 100, 200, 400, 800, 1500];

/// The strokes across the zones table, in order.
const zoneStrokes = ['free', 'back', 'breast', 'fly', 'im'];

String strokeName(String stroke) => switch (stroke) {
  'free' => 'Freestyle',
  'back' => 'Backstroke',
  'breast' => 'Breaststroke',
  'fly' => 'Butterfly',
  'im' => 'IM',
  _ => stroke,
};

/// Where a stroke's zone paces come from: its 400 pace per 100 and the
/// best time it was worked out from. [estimated] when it isn't a 400.
typedef ZoneBase = ({int per100Cs, SwimResult from, bool estimated});

/// Per stroke, which best times give the 400 pace, in order of
/// preference, and how to turn their pace per 100 into 400 pace: an 800
/// is a bit slower per 100, a 200 a bit faster, a 100 faster still.
const _baseSources = <String, List<(int, double)>>{
  'free': [(400, 1), (800, 1 / 1.03), (200, 1.045), (100, 1.10)],
  'im': [(400, 1), (200, 1.045)],
  'back': [(200, 1.045), (100, 1.10)],
  'breast': [(200, 1.045), (100, 1.10)],
  'fly': [(200, 1.045), (100, 1.10)],
};

/// A stroke's 400 pace in [course] from the swimmer's best times, or null
/// when they have no time to work it out from.
ZoneBase? zoneBase(
  Iterable<SwimResult> results,
  String course, [
  String stroke = 'free',
]) {
  final bests = {for (final r in personalBests(results, course)) r.event: r};
  for (final (d, factor) in _baseSources[stroke] ?? const <(int, double)>[]) {
    final best = bests[SwimEvent(stroke, d)];
    if (best == null) continue;
    return (
      per100Cs: (best.timeCs / (d / 100) * factor).round(),
      from: best,
      estimated: d != 400,
    );
  }
  return null;
}

/// Every stroke's 400 pace (strokes with no time are left out).
Map<String, ZoneBase> zoneBases(Iterable<SwimResult> results, String course) {
  final out = <String, ZoneBase>{};
  for (final s in zoneStrokes) {
    final b = zoneBase(results, course, s);
    if (b != null) out[s] = b;
  }
  return out;
}

/// "400 Free 5:10.20" / "200 Back 2:30.00 (est.)": what a stroke's zones
/// are worked out from.
String zoneBaseShort(ZoneBase b) =>
    '${b.from.event.label} ${formatSwimTime(b.from.timeCs)}'
    '${b.estimated ? ' (est.)' : ''}';

const _goalsNote =
    'Goal = that much faster than the best time. Effort = training speed '
    '(90% effort is slower than race pace). Under each race: the planned '
    'splits (first 50 a little faster, then negative splits), with the '
    'running total in grey. 15 m times are estimates.';

/// "White = REC recovery (91%)…": what each colour means.
final zoneLegend = [
  for (final z in urbanchekZones)
    '${z.name} ${z.energy} ${_zoneMeaning[z.energy]} ${z.percent}%',
].join(' · ');

const _zoneMeaning = {
  'REC': 'recovery',
  'EN1': 'aerobic',
  'EN2': 'threshold',
  'EN3': 'VO2 max',
  'SP1': 'race pace',
  'SP2': 'lactate',
};

final zoneNote =
    'Urbanchek colour zones: training paces from each stroke\'s 400 pace '
    '(worked out from a 200 or 100 when there is no 400, marked est.). '
    '% = speed compared with 400 pace. $zoneLegend.';

/// One row of the combined zones table: a label in column A and, per
/// stroke, the 400 pace to work from, at [metres].
typedef ZoneRow = ({String label, Map<String, ZoneBase> bases, int metres});

/// The strokes any row has a time for, in the usual order.
List<String> zoneStrokesIn(List<ZoneRow> rows) => [
  for (final s in zoneStrokes)
    if (rows.any((r) => r.bases.containsKey(s))) s,
];

/// One combined zones table: [first] heads column A (Distance or
/// Swimmer); across the top each stroke, with its colour zones under it.
/// [baseLine] adds the time each stroke is worked out from under its name
/// (when all rows share the same bases).
String zonesHtmlTable(
  String first,
  List<ZoneRow> rows, {
  bool baseLine = false,
}) {
  final strokes = zoneStrokesIn(rows);
  final n = urbanchekZones.length;
  final b = StringBuffer()
    ..write(
      '<table class="zones"><tr><th rowspan="2">${htmlEscape(first)}</th>',
    );
  for (final s in strokes) {
    final base = baseLine ? rows.first.bases[s] : null;
    b.write(
      '<th colspan="$n" class="stroke">${htmlEscape(strokeName(s))}'
      '${base == null ? '' : '<br><small>${htmlEscape(zoneBaseShort(base))}</small>'}'
      '</th>',
    );
  }
  b.write('</tr><tr>');
  for (var i = 0; i < strokes.length; i++) {
    for (final z in urbanchekZones) {
      b.write('<th style="background:${z.css}">${z.name}</th>');
    }
  }
  b.write('</tr>');
  for (final r in rows) {
    b.write('<tr><td>${htmlEscape(r.label)}</td>');
    for (final s in strokes) {
      final base = r.bases[s];
      if (base == null) {
        b.write('<td colspan="$n" class="none">No time</td>');
        continue;
      }
      for (final z in urbanchekZones) {
        b.write('<td>${zoneTime(z.timeFor(base.per100Cs, r.metres))}</td>');
      }
    }
    b.write('</tr>');
  }
  b.write('</table>');
  return b.toString();
}

/// A zone time for the tables: tenths only from 10 minutes up, so long
/// times fit ("10:32.6").
String zoneTime(int cs) {
  final t = formatSwimTime(cs);
  return cs >= 60000 ? t.substring(0, t.length - 1) : t;
}

/// A swimmer's zones table: distances down, strokes and zones across.
List<ZoneRow> swimmerZoneRows(Map<String, ZoneBase> bases) => [
  for (final d in zoneDistances) (label: '$d', bases: bases, metres: d),
];

const _zonesStyle =
    'table.zones{width:100%;table-layout:fixed}'
    'table.zones th,table.zones td{padding:2px 2px}'
    'table.zones th{text-align:center;white-space:normal;font-size:8px}'
    'table.zones th.stroke{background:#0B1220;color:#fff;font-size:12px}'
    'table.zones th.stroke small{color:#cfd8e3}'
    'table.zones td{font-size:8.5px}'
    'table.zones th:first-child{width:52px}'
    'table.zones td.none{text-align:center;color:#999}'
    'table.goals tr.race td{background:#f5f8ff;font-weight:bold}'
    'table.goals tr.split td{font-size:10px;color:#333;padding:2px 6px}';

/// A printable training sheet: the swimmer's combined Urbanchek zones
/// table, then one goals table per stroke.
String swimmerZonesHtml({
  required String swimmerName,
  required String course,
  required List<SwimResult> results,
  int every = 50,
}) {
  final bases = zoneBases(results, course);
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('Training sheet - $swimmerName')}</title>')
    ..write('<style>$_sheetStyle$_zonesStyle</style></head><body>')
    ..write('<h1>${htmlEscape('Training sheet: $swimmerName')}</h1>')
    ..write(
      '<p>${htmlEscape('${courseShort(course)} · splits every $every m · made '
      '${formatDate(DateTime.now())}')}<br>${htmlEscape(zoneNote)}</p>',
    );
  b.write(
    bases.isEmpty
        ? '<p>No times yet to work the zones out from.</p>'
        : '<h2>Urbanchek training zones</h2>'
              '${zonesHtmlTable('Distance', swimmerZoneRows(bases), baseLine: true)}',
  );
  b
    ..write('<h2 style="break-before:page">Goals by stroke</h2>')
    ..write('<p>${htmlEscape(_goalsNote)}</p>')
    ..write(goalsHtmlTables(results, course, every: every))
    ..write('</body></html>');
  return b.toString();
}

/// A printable group sheet of Urbanchek zone paces: one line per swimmer,
/// strokes and zones across, times per [per] metres.
String groupZonesHtml({
  required String groupName,
  required String course,
  required List<ZoneRow> rows,
  required int per,
}) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('Training zones - $groupName')}</title>')
    ..write('<style>$_sheetStyle$_zonesStyle</style></head><body>')
    ..write(
      '<h1>${htmlEscape('$groupName: training zones '
      '${courseShort(course)}')}</h1>',
    )
    ..write(
      '<p>${htmlEscape('Times per $per m · made ${formatDate(DateTime.now())}')}'
      '<br>${htmlEscape(zoneNote)}</p>',
    )
    ..write(zonesHtmlTable('Swimmer', rows))
    ..write('</body></html>');
  return b.toString();
}

/// Goals by stroke: for each stroke with a best time in [course], its
/// best times (one per distance, shortest first).
List<(String, List<SwimResult>)> goalsByStroke(
  Iterable<SwimResult> results,
  String course,
) {
  final bests = personalBests(results, course);
  return [
    for (final s in zoneStrokes)
      if (bests.any((b) => b.event.stroke == s))
        (
          s,
          bests.where((b) => b.event.stroke == s).toList()
            ..sort((a, b) => a.event.distance.compareTo(b.event.distance)),
        ),
  ];
}

/// One line of a stroke's goals table: the race ([race] true, whole-race
/// times) or one of its splits (time for that part, with the running
/// total), or its 15 m time.
typedef GoalRow = ({
  String label,
  List<int> times,
  List<int>? totals,
  bool race,
});

/// A race's line in the goals table, then its planned splits every
/// [every] metres (25 or 50) for each column. A 50 split into 50s has no
/// split lines, just its 15 m.
List<GoalRow> goalRows(SwimResult best, int every) {
  final d = best.event.distance;
  final rows = <GoalRow>[
    (
      label: '$d m',
      times: [for (final c in paceColumns) c.timeFrom(best.timeCs)],
      totals: null,
      race: true,
    ),
  ];
  final plan = paceTable(best.timeCs, d, every);
  final parts = plan.where((r) => r.totals != null).length;
  for (final r in plan) {
    if (r.totals != null && parts < 2) continue;
    rows.add((label: r.label, times: r.splits, totals: r.totals, race: false));
  }
  return rows;
}

/// One goals table per stroke: distance down column A, then best time,
/// goals and efforts across; under each race its splits every [every]
/// metres.
String goalsHtmlTables(
  Iterable<SwimResult> results,
  String course, {
  int every = 50,
}) {
  final b = StringBuffer();
  for (final (stroke, bests) in goalsByStroke(results, course)) {
    b
      ..write('<div class="event"><h2>${htmlEscape(strokeName(stroke))}</h2>')
      ..write(
        '<table class="goals"><tr><th>Distance</th>${_headerCells()}</tr>',
      );
    for (final best in bests) {
      for (final r in goalRows(best, every)) {
        b.write(
          r.race
              ? '<tr class="race"><td>${r.label}</td>'
              : '<tr class="split"><td>&nbsp;&nbsp;${r.label}</td>',
        );
        for (var c = 0; c < paceColumns.length; c++) {
          final total = r.totals?[c];
          b.write(
            '<td${c == 0 && r.race ? ' class="pb"' : ''}>'
            '${formatSwimTime(r.times[c])}'
            '${total != null && total != r.times[c] ? ' <small>${formatSwimTime(total)}</small>' : ''}'
            '</td>',
          );
        }
        b.write('</tr>');
      }
    }
    b.write('</table></div>');
  }
  return b.toString();
}
