import 'export/export.dart' show htmlEscape;
import 'logic.dart';
import 'models.dart';

/// Race pace: target times and splits worked out from a best time.
///
/// The race plan: the first 50 is a little faster (the dive), then every
/// 50 after it is a little faster than the one before (negative splits).
/// These are planning guides, not exact physics.

/// One column of the pace table: a goal (1-5% faster than the best time)
/// or a training effort (80-95% of race speed) with its Urbanchek colour
/// zone, like "85% (EN2)(RED)".
class PaceColumn {
  const PaceColumn(this.label, this.factor, {this.headerColour = 0xFFEEF4FF});

  /// "Goal -2%", "85% (EN2)(RED)", "Best time".
  final String label;

  /// Multiply the best time by this to get the column's time.
  final double factor;

  /// The header's background (ARGB): blue-grey for the best time, green
  /// for goals, the zone's colour for efforts.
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

/// Best time, the goal columns (1% to 5% faster) and the training effort
/// columns (95% down to 80% effort, i.e. slower), each effort labelled
/// with its Urbanchek energy zone and colour.
const paceColumns = <PaceColumn>[
  PaceColumn('Best time', 1),
  PaceColumn('Goal -1%', 0.99, headerColour: _goalColour),
  PaceColumn('Goal -2%', 0.98, headerColour: _goalColour),
  PaceColumn('Goal -3%', 0.97, headerColour: _goalColour),
  PaceColumn('Goal -4%', 0.96, headerColour: _goalColour),
  PaceColumn('Goal -5%', 0.95, headerColour: _goalColour),
  PaceColumn('95% (SP1)(PURPLE)', 100 / 95, headerColour: 0xFFE6D5FA),
  PaceColumn('90% (EN3)(BLUE)', 100 / 90, headerColour: 0xFFD3E4FF),
  PaceColumn('85% (EN2)(RED)', 100 / 85, headerColour: 0xFFFFD4D4),
  PaceColumn('80% (EN1)(WHITE)', 100 / 80, headerColour: 0xFFF7F7F7),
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
    'body{font-family:Arial,sans-serif;margin:16px;color:#0B1220}'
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
    'time. 80-95% = training effort with its Urbanchek zone (EN1 White, '
    'EN2 Red, EN3 Blue, SP1 Purple); 90% effort is slower than race pace. '
    '15 m times are estimates.';

/// A printable page with a swimmer's pace tables for every event in
/// [course] they have a best time in, split every [every] metres.
String swimmerPaceHtml({
  required String swimmerName,
  required String course,
  required List<SwimResult> results,
  required int every,
}) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape('Race pace - $swimmerName')}</title>')
    ..write('<style>$_sheetStyle</style></head><body>')
    ..write('<h1>${htmlEscape('Race pace: $swimmerName')}</h1>')
    ..write(
      '<p>${htmlEscape('${courseShort(course)} · splits every '
      '$every m · made ${formatDate(DateTime.now())}')}<br>'
      '${htmlEscape(_planNote)}</p>',
    );
  for (final best in personalBests(results, course)) {
    final d = best.event.distance;
    final size = splitChoices(d).lastWhere((s) => s <= every, orElse: () => 25);
    b
      ..write('<div class="event"><h2>')
      ..write(
        htmlEscape(
          '${best.event.label}: best ${formatSwimTime(best.timeCs)} '
          '(${tidyMeetName(best.meetName)}, ${formatDate(best.date)})',
        ),
      )
      ..write('</h2><table><tr><th>Split</th>${_headerCells()}</tr>');
    for (final row in paceTable(best.timeCs, d, size)) {
      b.write('<tr><td>${htmlEscape(row.label)}</td>');
      for (var c = 0; c < paceColumns.length; c++) {
        final total = row.totals?[c];
        final showTotal = total != null && total != row.splits[c];
        b.write(
          '<td${c == 0 ? ' class="pb"' : ''}>'
          '${formatSwimTime(row.splits[c])}'
          '${showTotal ? '<br><small>${formatSwimTime(total)}</small>' : ''}'
          '</td>',
        );
      }
      b.write('</tr>');
    }
    b.write('</table></div>');
  }
  b.write(
    '<p>Small grey numbers are the running total at that distance.</p>'
    '</body></html>',
  );
  return b.toString();
}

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
