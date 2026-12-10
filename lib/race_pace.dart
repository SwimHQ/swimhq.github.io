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

/// Every column of [paceColumns], in order.
final allIndexes = [for (var i = 0; i < paceColumns.length; i++) i];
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

/// The goal columns (Goal -1% to -5%) and effort columns (95% to 80%),
/// as indexes into [paceColumns].
const goalColumnChoices = [1, 2, 3, 4, 5];
const effortColumnChoices = [6, 7, 8, 9];

/// "Show all" and "show none" in the goal and effort dropdowns.
const allColumns = 0;
const noColumns = -1;

/// The [paceColumns] to show: best time, then the chosen goal and effort
/// columns ([allColumns], [noColumns] or one column's index).
List<int> shownColumns({int goal = allColumns, int effort = allColumns}) {
  List<int> pick(int v, List<int> all) => switch (v) {
    allColumns => all,
    noColumns => const [],
    _ => [v],
  };
  return [
    0,
    ...pick(goal, goalColumnChoices),
    ...pick(effort, effortColumnChoices),
  ];
}

String _headerCells([List<int>? cols]) => [
  for (final c in [for (final i in cols ?? allIndexes) paceColumns[i]])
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

/// One training zone column. Each zone time comes from the swimmer's own
/// best time in that stroke and distance: [timeFactor] times it (1 = the
/// best time; more = slower).
class PaceZone {
  const PaceZone(
    this.heading,
    this.timeFactor,
    this.argb, {
    this.fromEvent = true,
  });

  /// True: worked out from the best time in that event. False: from the
  /// stroke's 200/400 pace (the aerobic zones).
  final bool fromEvent;

  /// The column heading: "White", "EN2".
  final String heading;
  final double timeFactor;
  final int argb;

  /// The zone's speed as a share of best-time speed, as a whole percent.
  int get percent => (100 / timeFactor).round();

  String get css => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// The zone's time from a best time (hundredths).
  int timeFrom(int bestCs) => (bestCs * timeFactor).round();

  /// The zone's time in one cell of the zones table, or null when the
  /// swimmer has no time to work it out from.
  int? cell(ZoneRow r, String stroke) {
    if (fromEvent) {
      final best = r.bests[stroke];
      return best == null ? null : timeFrom(best);
    }
    final per100 = r.bases[stroke];
    return per100 == null
        ? null
        : (per100 * r.metres / 100 * timeFactor).round();
  }
}

const _white = 0xFFF7F7F7;
const _pink = 0xFFFFE0EC;
const _red = 0xFFFFD4D4;
const _blue = 0xFFD3E4FF;
const _purple = 0xFFE6D5FA;
const _green = 0xFFD6F5DD;

/// Urbanchek's colour zones, easiest first (Miguel, 2026-12-08): White,
/// Pink and Red from the stroke's 200/400 pace (factors on 400 pace, from
/// the Urbanchek-style Stanford chart); Blue, Purple and Green from the
/// best time in that event (Green = the best time).
const urbanchekZones = <PaceZone>[
  PaceZone('White', 1.102, _white, fromEvent: false),
  PaceZone('Pink', 1.067, _pink, fromEvent: false),
  PaceZone('Red', 1.047, _red, fromEvent: false),
  PaceZone('Blue', 1.065, _blue),
  PaceZone('Purple', 1.022, _purple),
  PaceZone('Green', 1.0, _green),
];

/// The traditional energy zones (Miguel's chart): REC recovery, EN1 =
/// White, EN2 = Pink, EN3 = Red/Blue, SP1 = Purple, SP2 = Green, SP3
/// alactic sprint (a little faster than best-time speed, short reps).
/// REC to EN2 from the 200/400 pace; EN3 and up from the event best.
const energyZones = <PaceZone>[
  PaceZone('REC', 1.15, 0xFFEEEEEE, fromEvent: false),
  PaceZone('EN1', 1.102, _white, fromEvent: false),
  PaceZone('EN2', 1.067, _pink, fromEvent: false),
  PaceZone('EN3', 1.08, 0xFFE8D8F0),
  PaceZone('SP1', 1.022, _purple),
  PaceZone('SP2', 1.0, _green),
  PaceZone('SP3', 0.98, 0xFFFFF1C2),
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

const _goalsNote =
    'Goal = that much faster than the best time. Effort = training speed '
    '(90% effort is slower than race pace). Under each race: the planned '
    'splits (first 50 a little faster, then negative splits), with the '
    'running total in grey. 15 m times are estimates.';

/// One row of the combined zones table: a label in column A, the
/// distance, and per stroke the best time at that distance ([bests]) and
/// the 200/400 pace per 100 ([bases]), both in hundredths.
typedef ZoneRow = ({
  String label,
  int metres,
  Map<String, int> bests,
  Map<String, int> bases,
});

/// Per stroke, its 400 pace per 100 in [course]: from the best 400, or
/// else the best 200 (a 200 is a bit faster per 100, so x1.045).
Map<String, int> basesIn(Iterable<SwimResult> results, String course) {
  final bests = {for (final r in personalBests(results, course)) r.event: r};
  final out = <String, int>{};
  for (final s in zoneStrokes) {
    final b400 = bests[SwimEvent(s, 400)];
    final b200 = bests[SwimEvent(s, 200)];
    if (b400 != null) {
      out[s] = (b400.timeCs / 4).round();
    } else if (b200 != null) {
      out[s] = (b200.timeCs / 2 * 1.045).round();
    }
  }
  return out;
}

/// One zones row for [metres]: event bests and 200/400 bases.
ZoneRow zoneRow(
  String label,
  Iterable<SwimResult> results,
  String course,
  int metres,
) => (
  label: label,
  metres: metres,
  bests: bestsAt(results, course, metres),
  bases: basesIn(results, course),
);

/// Per stroke, the best time in [course] over [metres] (strokes with no
/// time at that distance are left out).
Map<String, int> bestsAt(
  Iterable<SwimResult> results,
  String course,
  int metres,
) {
  final bests = {for (final r in personalBests(results, course)) r.event: r};
  return {
    for (final s in zoneStrokes)
      if (bests[SwimEvent(s, metres)] case final b?) s: b.timeCs,
  };
}

/// The strokes any row has a time for, in the usual order.
List<String> zoneStrokesIn(List<ZoneRow> rows) => [
  for (final s in zoneStrokes)
    if (rows.any((r) => r.bests.containsKey(s) || r.bases.containsKey(s))) s,
];

/// One combined zones table: [first] heads column A (Distance or
/// Swimmer); across the top each stroke, with its colour zones under it.
/// A blank cell means no best time in that stroke and distance.
String zonesHtmlTable(
  String first,
  List<ZoneRow> rows, [
  List<PaceZone> zones = urbanchekZones,
]) {
  final strokes = zoneStrokesIn(rows);
  // Up to 3 strokes per table so the times stay readable on A4; the rest
  // go in a second table under it.
  const perTable = 3;
  return [
    for (var i = 0; i < strokes.length; i += perTable)
      _zonesHtmlPart(
        first,
        rows,
        zones,
        strokes.sublist(i, (i + perTable).clamp(0, strokes.length)),
      ),
  ].join();
}

String _zonesHtmlPart(
  String first,
  List<ZoneRow> rows,
  List<PaceZone> zones,
  List<String> strokes,
) {
  final n = zones.length;
  final firstClass = first == 'Swimmer' ? 'name' : 'dist';
  final b = StringBuffer()
    ..write(
      '<table class="zones${n > 6 ? ' tight' : ''}"><tr>'
      '<th rowspan="2" class="$firstClass">${htmlEscape(first)}</th>',
    );
  for (final s in strokes) {
    b.write(
      '<th colspan="$n" class="stroke">${htmlEscape(strokeName(s))}</th>',
    );
  }
  b.write('</tr><tr>');
  for (var i = 0; i < strokes.length; i++) {
    for (final z in zones) {
      b.write('<th style="background:${z.css}">${z.heading}</th>');
    }
  }
  b.write('</tr>');
  for (final r in rows) {
    b.write('<tr><td class="$firstClass">${htmlEscape(r.label)}</td>');
    for (final s in strokes) {
      for (final z in zones) {
        final t = z.cell(r, s);
        b.write('<td>${t == null ? '' : zoneTime(t)}</td>');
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

/// A swimmer's zones table: distances down, strokes and zones across,
/// each row from the best times at that distance.
List<ZoneRow> swimmerZoneRows(Iterable<SwimResult> results, String course) => [
  for (final d in zoneDistances) zoneRow('$d', results, course, d),
];

const _zonesStyle =
    'table.zones{width:100%;table-layout:fixed;margin-bottom:14px;'
    'break-inside:avoid}'
    'table.zones th,table.zones td{padding:3px 3px}'
    'table.zones th{text-align:center;white-space:normal;font-size:10px}'
    'table.zones th.stroke{background:#0B1220;color:#fff;font-size:13px}'
    'table.zones td{font-size:11px}'
    'table.zones .dist{width:60px}'
    'table.zones .name{width:150px;white-space:normal;text-align:left}'
    'table.zones.tight td{font-size:10px;padding:3px 2px}'
    'table.goals tr.race td{background:#f5f8ff;font-weight:bold}'
    'table.goals tr.split td{font-size:10px;color:#333;padding:2px 6px}';

/// A printable training sheet: the swimmer's combined Urbanchek zones
/// table, then one goals table per stroke.
String swimmerZonesHtml({
  required String swimmerName,
  required String course,
  required List<SwimResult> results,
  int every = 50,
  List<PaceZone> zones = urbanchekZones,
  List<int>? columns,
}) {
  final rows = swimmerZoneRows(results, course);
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('Training sheet - $swimmerName')}</title>')
    ..write('<style>$_sheetStyle$_zonesStyle</style></head><body>')
    ..write('<h1>${htmlEscape('Training sheet: $swimmerName')}</h1>')
    ..write(
      '<p>${htmlEscape('${courseShort(course)} · splits every $every m · '
      'made ${formatDate(DateTime.now())}')}</p>',
    );
  if (zoneStrokesIn(rows).isNotEmpty) {
    b.write(
      '<h2>Training zones</h2>${zonesHtmlTable('Distance', rows, zones)}',
    );
  }
  b
    ..write('<h2 style="break-before:page">Goals by stroke</h2>')
    ..write('<p>${htmlEscape(_goalsNote)}</p>')
    ..write(goalsHtmlTables(results, course, every: every, columns: columns))
    ..write('</body></html>');
  return b.toString();
}

/// A printable group sheet of Urbanchek zone paces: one line per swimmer,
/// strokes and zones across, from each swimmer's best [per] m times.
String groupZonesHtml({
  required String groupName,
  required String course,
  required List<ZoneRow> rows,
  required int per,
  List<PaceZone> zones = urbanchekZones,
}) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('Training zones - $groupName')}</title>')
    ..write('<style>$_sheetStyle$_zonesStyle</style></head><body>')
    ..write(
      '<h1>${htmlEscape('$groupName: $per m training zones '
      '(${courseShort(course)})')}</h1>',
    )
    ..write('<p>${htmlEscape('Made ${formatDate(DateTime.now())}')}</p>')
    ..write(zonesHtmlTable('Swimmer', rows, zones))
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

/// The planned times at 15 m, 25 m and 40 m of a long course 50 swum in
/// [totalCs]: 40 m is 15 m into the second 25, at that 25's pace.
List<int> lcm50Marks(int totalCs) {
  final s = splitsPer25(totalCs, 50);
  return [fifteenMetres(totalCs, 50)!, s[0], s[0] + (s[1] * 15 / 25).round()];
}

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
  // LCM 50s: times at 15 m, 25 m and 40 m (no turn to split at).
  if (d == 50 && best.course == 'lcm') {
    final at = [
      for (final c in paceColumns) lcm50Marks(c.timeFrom(best.timeCs)),
    ];
    for (final (i, m) in const [(0, 15), (1, 25), (2, 40)]) {
      rows.add((
        label: '$m m',
        times: [for (final a in at) a[i]],
        totals: null,
        race: false,
      ));
    }
    return rows;
  }
  // 400 and longer: always by 50s, so the table isn't too long.
  final plan = paceTable(best.timeCs, d, d >= 400 ? 50 : every);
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
  List<int>? columns,
}) {
  final cols = columns ?? allIndexes;
  final b = StringBuffer();
  for (final (stroke, bests) in goalsByStroke(results, course)) {
    b
      ..write('<div class="event"><h2>${htmlEscape(strokeName(stroke))}</h2>')
      ..write(
        '<table class="goals"><tr><th>Distance</th>${_headerCells(cols)}</tr>',
      );
    for (final best in bests) {
      for (final r in goalRows(best, every)) {
        b.write(
          r.race
              ? '<tr class="race"><td>${r.label}</td>'
              : '<tr class="split"><td>&nbsp;&nbsp;${r.label}</td>',
        );
        for (final c in cols) {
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
