/// The coaches' training plan: what each group does on each day, what it
/// really swam, and reading a plan from a PDF. Only coaches can open any of
/// this; the database refuses everyone else.
library;

import 'dart:convert';

import 'logic.dart';

/// "3,700".
String withCommas(int n) =>
    '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// "3,700 m", or "1,000-1,300 m" for a range.
String formatMetres(int from, [int? to]) =>
    '${withCommas(from)}${to == null || to == from ? '' : '-${withCommas(to)}'}'
    ' m';

/// Reads "3,200", "3200 m" or "1,000-1,300". Null when it isn't metres, or
/// more than anyone swims in a day.
({int from, int to})? parseMetres(String text, {bool range = true}) {
  final m = RegExp(r'^(\d+)(?:-(\d+))?m?$')
      .firstMatch(text.replaceAll(RegExp(r'[,\s]'), '').toLowerCase());
  if (m == null || m[2] != null && !range) return null;
  final from = int.tryParse(m[1]!);
  final to = m[2] == null ? from : int.tryParse(m[2]!);
  if (from == null || to == null || to < from || to > 50000) return null;
  return (from: from, to: to);
}

/// One group's plan for one day.
class PlanDay {
  const PlanDay({
    required this.day,
    required this.focus,
    this.groupId = '',
    this.from,
    this.to,
    this.optional = false,
    this.goal = '',
    this.easyWeek = false,
    this.changed = false,
    this.canPutBack = false,
  });

  factory PlanDay.fromRow(Map<String, dynamic> r) => PlanDay(
    groupId: r['group_id'] as String,
    day: DateTime.parse(r['day'] as String),
    focus: r['focus'] as String,
    from: (r['metres_from'] as num?)?.toInt(),
    to: (r['metres_to'] as num?)?.toInt(),
    optional: r['optional'] == true,
    goal: r['goal'] as String? ?? '',
    easyWeek: r['easy_week'] == true,
    changed: r['changed_at'] != null,
    canPutBack: r['before'] != null,
  );

  final String groupId;
  final DateTime day;

  /// What the day is about: "Technique", "Race pace", "Meet".
  final String focus;

  /// The metres, null on days without any (meets). Different when the plan
  /// gives a range.
  final int? from;
  final int? to;

  /// The metres can be left out (Saturdays).
  final bool optional;
  final String goal;
  final bool easyWeek;

  /// A coach changed this day, or typed it in.
  final bool changed;

  /// An uploaded plan said something else before.
  final bool canPutBack;

  /// "3,700 m", or null without metres.
  String? get metres => from == null ? null : formatMetres(from!, to);

  /// "Technique, 3,700 m".
  String get title => [focus, ?metres].join(', ');

  Map<String, dynamic> toRow(String groupId) => {
    'group_id': groupId,
    'day': dbDate(day),
    'focus': focus,
    'metres_from': from,
    'metres_to': to,
    'optional': optional,
    'goal': goal,
    'easy_week': easyWeek,
  };
}

/// What a group really swam on a day.
class SwumDay {
  const SwumDay({
    required this.groupId,
    required this.day,
    required this.from,
    required this.to,
    this.note,
  });

  factory SwumDay.fromRow(Map<String, dynamic> r) => SwumDay(
    groupId: r['group_id'] as String,
    day: DateTime.parse(r['day'] as String),
    from: (r['metres_from'] as num).toInt(),
    to: (r['metres_to'] as num).toInt(),
    note: r['note'] as String?,
  );

  final String groupId;
  final DateTime day;
  final int from;
  final int to;
  final String? note;

  String get metres => formatMetres(from, to);

  /// Whether it is what [plan] said.
  bool matches(PlanDay? plan) =>
      plan != null && plan.from == from && plan.to == to ||
      // One number inside the plan's range is as planned too.
      plan?.from != null && from == to && from >= plan!.from! && to <= plan.to!;
}

/// A week's metres from Monday to Friday, leaving out optional days.
({int from, int to}) plannedMetres(Iterable<PlanDay> days) {
  var from = 0, to = 0;
  for (final d in days) {
    if (d.optional || d.day.weekday > DateTime.friday) continue;
    from += d.from ?? 0;
    to += d.to ?? 0;
  }
  return (from: from, to: to);
}

/// What was swum on the days [plannedMetres] counts.
({int from, int to}) swumMetres(
  Iterable<SwumDay> swum,
  Iterable<PlanDay> plan,
) {
  final optional = {
    for (final d in plan)
      if (d.optional) d.day,
  };
  var from = 0, to = 0;
  for (final s in swum) {
    if (optional.contains(s.day) || s.day.weekday > DateTime.friday) continue;
    from += s.from;
    to += s.to;
  }
  return (from: from, to: to);
}

/// "Week 1 of 26" on [today], from the plan's [first] and [last] day.
String planProgress(DateTime first, DateTime last, [DateTime? today]) {
  final now = dateOnly(today);
  if (now.isAfter(last)) return 'Finished ${formatDayShort(last)}';
  final weeks = weekNumber(first, last);
  if (now.isBefore(first)) {
    return '$weeks ${weeks == 1 ? 'week' : 'weeks'}, '
        'starts ${formatDayShort(first)}';
  }
  return 'Week ${weekNumber(first, now)} of $weeks';
}

/// Which week of a plan that starts on [first] the [day] is in, from 1.
int weekNumber(DateTime first, DateTime day) {
  // In UTC, so a change of the clocks can't lose an hour.
  DateTime monday(DateTime d) {
    final m = weekStart(d);
    return DateTime.utc(m.year, m.month, m.day);
  }

  return monday(day).difference(monday(first)).inDays ~/ 7 + 1;
}

/// "January 4 to 9", "May 31 to June 5": Monday to Saturday.
String weekDates(DateTime monday) {
  final end = DateTime(monday.year, monday.month, monday.day + 5);
  return '${monthName(monday.month)} ${monday.day} to '
      '${end.month == monday.month ? '' : '${monthName(end.month)} '}'
      '${end.day}';
}

// ---------- Reading the PDF ---------------------------------------------

/// One group of an uploaded plan.
class ParsedPlanGroup {
  ParsedPlanGroup(this.name, this.otherName);

  /// "Marlins".
  final String name;

  /// The smaller line under it, such as "Seniors". Null when there is none.
  String? otherName;
  final List<PlanDay> days = [];
}

/// What a plan PDF said.
class ParsedPlan {
  ParsedPlan({
    required this.groups,
    required this.weekNotes,
    required this.weeks,
    required this.noTraining,
    required this.problems,
  });
  final List<ParsedPlanGroup> groups;

  /// Monday -> such as "Sat-Sun Jan 30-31: Time trial".
  final Map<DateTime, String> weekNotes;
  final int weeks;

  /// Days on which no group trains.
  final List<DateTime> noTraining;

  /// What the coach should check by eye.
  final List<String> problems;

  Iterable<PlanDay> get _all => groups.expand((g) => g.days);
  int get goals =>
      _all.where((d) => d.focus.toLowerCase() != 'no training').length;
  DateTime get first =>
      _all.map((d) => d.day).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get last =>
      _all.map((d) => d.day).reduce((a, b) => a.isAfter(b) ? a : b);
}

class _Word {
  const _Word(this.text, this.x, this.y, this.width);
  final String text;
  final double x;
  final double y; // up from the bottom of the page
  final double width;
}

class _Line {
  _Line(this.y, this.words);
  final double y;
  final List<_Word> words;

  /// The words with one space where there is room between them.
  late final String text = () {
    final out = StringBuffer();
    double? end;
    for (final w in words) {
      if (end != null && w.x - end > 1) out.write(' ');
      out.write(w.text);
      end = w.x + w.width;
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }();
}

/// Words on the same height as lines, from the top down.
List<_Line> _lines(Iterable<_Word> words) {
  final sorted = [...words]..sort((a, b) => b.y.compareTo(a.y));
  final lines = <_Line>[];
  for (final w in sorted) {
    if (lines.isNotEmpty && (lines.last.y - w.y).abs() <= 2.5) {
      lines.last.words.add(w);
    } else {
      lines.add(_Line(w.y, [w]));
    }
  }
  for (final l in lines) {
    l.words.sort((a, b) => a.x.compareTo(b.x));
  }
  return lines;
}

const _dayNames = 'Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday';
final _heading = RegExp(
  r'^Week (\d+)\s*:\s*([A-Za-z]+) (\d+) to (?:([A-Za-z]+) )?(\d+)\b\s*(.*)$',
  caseSensitive: false,
);
final _dayName = RegExp('^($_dayNames)\\b', caseSensitive: false);
final _first = RegExp(
  r'^(.+?)(?: ([\d,]+)(?:\s*(?:[-\u2013]|to)\s*([\d,]+))? ?m)?( optional)?$',
  caseSensitive: false,
);

/// Only metres: "3,700 m", "1,000 to 1,300 m optional".
final _onlyMetres = RegExp(
  r'^([\d,]+)(?:\s*(?:[-\u2013]|to)\s*([\d,]+))? ?m( optional)?$',
  caseSensitive: false,
);
final _easyWeek = RegExp('easy week', caseSensitive: false);

/// "Marlins, easy week" is about the Marlins.
String _base(String label) => label.split(',').first.trim();

/// The groups a row is for: "Marlins + Rays" is for both.
List<String> _members(String label) => [
  for (final part in _base(label).split('+'))
    if (part.trim().isNotEmpty) part.trim(),
];

/// A row of a week's table. Its goals, or only metres for a group in the row
/// with goals above it.
class _Row {
  _Row(this.lines, {this.metresOnly = false});
  final List<_Line> lines;
  final bool metresOnly;

  /// Under a row with goals: the rows that give its groups' metres.
  final List<_Row> metres = [];

  String get label => lines.first.text;
  double get middle => (lines.first.y + lines.last.y) / 2;
}

/// The month a word such as "Jan" or "January" is.
int? monthNumber(String name) {
  for (var m = 1; m <= 12; m++) {
    if (name.length >= 3 &&
        monthName(m).toLowerCase().startsWith(name.toLowerCase())) {
      return m;
    }
  }
  return null;
}

/// Reads a plan PDF. [pagesJson] is a list of pages, each a list of
/// [text, x, y, width] (see pickPdfWords). It needs a table for each week,
/// under a heading such as "Week 1: January 4 to 9", with a row for each
/// group and a column for each day. Gives a plan without groups when there
/// are no such tables.
ParsedPlan parseTrainingPlan(
  String pagesJson, {
  String fileName = '',
  DateTime? today,
}) {
  final pages = [
    for (final page in jsonDecode(pagesJson) as List)
      [
        for (final w in page as List)
          if ((w[0] as String).trim().isNotEmpty)
            _Word(
              (w[0] as String).trim(),
              (w[1] as num).toDouble(),
              (w[2] as num).toDouble(),
              (w[3] as num).toDouble(),
            ),
      ],
  ];
  final yearIn = RegExp(r'\b20\d\d\b');
  int? year;
  for (final text in [
    for (final p in pages)
      for (final l in _lines(p)) l.text,
    fileName,
  ]) {
    final m = yearIn.firstMatch(text);
    if (m != null) {
      year = int.parse(m[0]!);
      break;
    }
  }
  year ??= dateOnly(today).year;

  final groups = <String, ParsedPlanGroup>{};
  final notes = <DateTime, String>{};
  final problems = <String>[];
  final closed = <DateTime, int>{};
  final open = <DateTime>{};
  var weeks = 0;
  DateTime? lastMonday;

  for (final page in pages) {
    final lines = _lines(page);
    final starts = [
      for (final (i, l) in lines.indexed)
        if (_heading.hasMatch(l.text)) i,
    ];
    for (final (n, at) in starts.indexed) {
      final m = _heading.firstMatch(lines[at].text)!;
      final week = 'Week ${m[1]}';
      final month = monthNumber(m[2]!);
      if (month == null) {
        problems.add('$week: its dates could not be read.');
        continue;
      }
      var start = DateTime(year!, month, int.parse(m[3]!));
      // A plan that runs into the next year.
      if (lastMonday != null &&
          start.isBefore(lastMonday.subtract(const Duration(days: 180)))) {
        start = DateTime(++year, month, int.parse(m[3]!));
      }
      final monday = weekStart(start);

      // The line with the day names, and where each column starts.
      final end = n + 1 < starts.length ? starts[n + 1] : lines.length;
      final heads = [
        for (var i = at + 1; i < end; i++)
          if (lines[i].words.where((w) => _dayName.hasMatch(w.text)).length >=
              3)
            i,
      ];
      if (heads.isEmpty) {
        problems.add('$week: no table was found.');
        continue;
      }
      weeks++;
      lastMonday = monday;
      if (m[6]!.trim().isNotEmpty) {
        final note = m[6]!.trim();
        notes[monday] = note.length > 300 ? note.substring(0, 300) : note;
      }
      final head = lines[heads.first].words;
      final columns = <({double x, DateTime day, int weekday})>[];
      for (final (i, w) in head.indexed) {
        final name = _dayName.firstMatch(w.text)?[1];
        if (name == null) continue;
        final weekday = weekdayNames.indexWhere(
          (d) => d.toLowerCase() == name.toLowerCase(),
        );
        final day = DateTime(monday.year, monday.month, monday.day + weekday);
        // "Monday 4": the number is in the same piece, or the next one.
        final number =
            RegExp(r'\d+$').firstMatch(w.text)?[0] ??
            (i + 1 < head.length && RegExp(r'^\d+$').hasMatch(head[i + 1].text)
                ? head[i + 1].text
                : null);
        if (number != null && int.parse(number) != day.day) {
          problems.add(
            '$week: "$name $number" should be ${monthName(day.month)} '
            '${day.day}.',
          );
        }
        columns.add((x: w.x - 4, day: day, weekday: weekday));
      }

      // The table stops at the list of colours or the page number. The list
      // starts at the left, where a row of the table has its group.
      bool ends(_Line l) =>
          RegExp(r'\d+ ?/ ?\d+$').hasMatch(l.text) ||
          l.words.first.x < columns.first.x &&
              RegExp(r'^(Technique|Easy|Aerobic|Threshold|Speed|Power)\b')
                  .hasMatch(l.text) &&
              RegExp(r'\b(Technique|Easy|Aerobic|Threshold|Speed|Power)\b')
                      .allMatches(l.text)
                      .length >=
                  4;
      var stop = heads.first + 1;
      while (stop < end && !ends(lines[stop])) {
        stop++;
      }
      final words = [
        for (var i = heads.first + 1; i < stop; i++) ...lines[i].words,
      ];

      // What is in each column, and which lines there are only metres.
      final inColumns = [
        for (final (c, column) in columns.indexed)
          _lines(
            words.where(
              (w) =>
                  w.x >= column.x &&
                  (c + 1 == columns.length || w.x < columns[c + 1].x),
            ),
          ),
      ];
      _Line? metresAt(List<_Line> column, double y) => column
          .where((l) => (l.y - y).abs() <= 3 && _onlyMetres.hasMatch(l.text))
          .firstOrNull;

      // Only metres all along the row: "15 m" can also end a goal.
      bool onlyMetresAt(double y) {
        final there = [
          for (final c in inColumns)
            for (final l in c)
              if ((l.y - y).abs() <= 3) l.text,
        ];
        return there.isNotEmpty && there.every(_onlyMetres.hasMatch);
      }

      // The groups: a name, and often a smaller line close under it. Some
      // plans give the goals once for two groups ("Marlins + Rays") and
      // then each group's metres in a row of its own.
      final rows = <_Row>[];
      for (final l in _lines(words.where((w) => w.x < columns.first.x))) {
        final last = rows.lastOrNull;
        final names = last == null ? const <String>[] : _members(last.label);
        if (last != null &&
            (onlyMetresAt(l.y) ||
                names.length > 1 && names.contains(_base(l.text)))) {
          last.metres.add(_Row([l], metresOnly: true));
        } else if (last != null &&
            last.metres.isEmpty &&
            last.lines.last.y - l.y < 16) {
          last.lines.add(l);
        } else {
          rows.add(_Row([l]));
        }
      }
      if (rows.isEmpty) {
        problems.add('$week: no groups were found.');
        continue;
      }
      // A metres row that is not for one of the groups above it.
      for (final row in rows) {
        final names = _members(row.label);
        if (names.length < 2) continue;
        for (final m in row.metres) {
          if (!names.contains(_base(m.label))) {
            problems.add(
              '$week: "${m.label}" is not one of ${row.label}, so its metres '
              'were left out.',
            );
          }
        }
      }
      for (final (c, column) in columns.indexed) {
        final metresLines = {
          for (final row in rows)
            for (final m in row.metres)
              m: metresAt(inColumns[c], m.lines.first.y),
        };
        final cells = _splitIntoRows(
          [
            for (final l in inColumns[c])
              if (!metresLines.containsValue(l)) l,
          ],
          [for (final row in rows) row.middle],
        );
        for (final (r, cell) in cells.indexed) {
          final row = rows[r];
          if (cell.isEmpty) {
            problems.add(
              '${row.label}, ${formatDayShort(column.day)}: nothing was '
              'found.',
            );
            continue;
          }
          // "After June 30": outside the plan.
          if (RegExp(r'^After\b', caseSensitive: false).hasMatch(cell.first)) {
            continue;
          }
          final f = _first.firstMatch(cell.first)!;
          int? number(String? s) =>
              s == null ? null : int.parse(s.replaceAll(',', ''));
          var focus = f[1]!;
          if (focus.length > 60) {
            problems.add(
              '${row.label}, ${formatDayShort(column.day)}: please check this '
              'day.',
            );
            focus = focus.substring(0, 60);
          }
          // Lines go on after a hyphen without a space ("push-offs").
          final goal = cell
              .skip(1)
              .fold(
                '',
                (a, b) => a.isEmpty || a.endsWith('-') ? a + b : '$a $b',
              );
          final names = _members(row.label);
          final under = row.lines.length > 1 ? row.lines[1].text : null;
          for (final name in names) {
            // One group: the metres are its own, whatever the label says.
            final own = row.metres
                .where((m) => names.length == 1 || _base(m.label) == name)
                .firstOrNull;
            final line = own == null ? null : metresLines[own];
            final m = line == null ? null : _onlyMetres.firstMatch(line.text);
            final labels = [row.label, ?under, ?own?.label];
            final easy = labels.any(_easyWeek.hasMatch);
            final group = groups.putIfAbsent(
              name.toLowerCase(),
              () => ParsedPlanGroup(name, null),
            );
            // A smaller name for the same group, such as "Seniors".
            final other = under ?? own?.label;
            if (names.length == 1 &&
                other != null &&
                !_easyWeek.hasMatch(other) &&
                _base(other) != name) {
              group.otherName ??= other;
            }
            final from = number(m == null ? f[2] : m[1]);
            group.days.add(
              PlanDay(
                day: column.day,
                focus: focus,
                from: from,
                to: number(m == null ? f[3] : m[2]) ?? from,
                optional: (m == null ? f[4] : m[3]) != null,
                goal: goal.length > 500 ? goal.substring(0, 500) : goal,
                easyWeek: easy,
              ),
            );
          }
          if (focus.toLowerCase() == 'no training') {
            closed[column.day] = (closed[column.day] ?? 0) + 1;
          } else {
            open.add(column.day);
          }
        }
      }
    }
  }
  return ParsedPlan(
    groups: [
      for (final g in groups.values)
        if (g.days.isNotEmpty) g,
    ],
    weekNotes: notes,
    weeks: weeks,
    noTraining: closed.keys.where((d) => !open.contains(d)).toList()..sort(),
    problems: problems,
  );
}

/// Shares a column's [lines] out over the table's rows. The PDF has no
/// lines we can read between rows, but each cell sits in the middle of its
/// row: this picks the split whose cells sit closest to the [middles].
List<List<String>> _splitIntoRows(List<_Line> lines, List<double> middles) {
  final n = lines.length, rows = middles.length;
  const empty = 20.0; // an empty cell, only when nothing else fits
  // best[r][i]: how far off the first r rows are, using the first i lines.
  final best = [
    for (var r = 0; r <= rows; r++) List.filled(n + 1, double.infinity),
  ];
  final from = [for (var r = 0; r <= rows; r++) List.filled(n + 1, 0)];
  best[0][0] = 0;
  for (var r = 1; r <= rows; r++) {
    for (var i = 0; i <= n; i++) {
      for (var j = 0; j <= i; j++) {
        if (best[r - 1][j].isInfinite) continue;
        final off = i == j
            ? empty
            : ((lines[j].y + lines[i - 1].y) / 2 - middles[r - 1]).abs();
        final cost = best[r - 1][j] + off;
        if (cost < best[r][i]) {
          best[r][i] = cost;
          from[r][i] = j;
        }
      }
    }
  }
  final out = List.generate(rows, (_) => <String>[]);
  var i = n;
  for (var r = rows; r > 0; r--) {
    final j = from[r][i];
    out[r - 1] = [for (final l in lines.sublist(j, i)) l.text];
    i = j;
  }
  return out;
}

/// The club's group a plan's group is, by name: "Marlins" is
/// "Marlins (Seniors)". Null when none or several fit.
String? matchPlanGroup(
  ParsedPlanGroup group,
  Iterable<({String id, String name})> clubGroups,
) {
  String tidy(String s) =>
      ' ${s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim()} ';
  for (final name in [group.name, ?group.otherName]) {
    final same = [
      for (final g in clubGroups)
        if (tidy(g.name) == tidy(name)) g.id,
    ];
    if (same.length == 1) return same.single;
    final inside = [
      for (final g in clubGroups)
        if (tidy(g.name).contains(tidy(name))) g.id,
    ];
    if (inside.length == 1) return inside.single;
  }
  return null;
}
