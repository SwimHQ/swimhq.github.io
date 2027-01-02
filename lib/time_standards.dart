// Time standards (qualifying times): reading a standards PDF, and
// working out which level a time reaches and what the next level needs.
//
// The reader expects tables like the national Age Band Time Standard:
//
//   BOYS-18    50FR     100FR    200FR  ...
//   AAAA       00:23.6  00:52.3  01:56.4 ...
//   AAA        00:24.5  00:54.2  02:00.7 ...
//
// A heading line names boys/girls, the age ("18", "19&OVER",
// "10&UNDER", "11-12") and the events. Each line under it is one level
// with one time per event. Levels are listed fastest first.

import 'logic.dart';
import 'models.dart';

/// One qualifying time: the time a boy/girl of these ages needs in one
/// event to reach [level].
class StandardCut {
  const StandardCut({
    required this.gender,
    required this.ageMin,
    required this.ageMax,
    required this.stroke,
    required this.distance,
    required this.level,
    required this.timeCs,
  });

  final String gender; // 'male' or 'female'
  final int ageMin;
  final int? ageMax; // null = and over
  final String stroke;
  final int distance;
  final String level;
  final int timeCs;

  SwimEvent get event => SwimEvent(stroke, distance);

  bool coversAge(int age) =>
      age >= ageMin && (ageMax == null || age <= ageMax!);

  Map<String, dynamic> toJson() => {
    'gender': gender,
    'age_min': ageMin,
    'age_max': ageMax,
    'stroke': stroke,
    'distance': distance,
    'level': level,
    'time_cs': timeCs,
  };
}

/// One table found in the PDF, e.g. "Boys 18" with 12 levels.
class StandardTable {
  StandardTable(this.gender, this.ageMin, this.ageMax, this.events);
  final String gender;
  final int ageMin;
  final int? ageMax;
  final List<SwimEvent?> events; // null = an event the app doesn't use
  final List<String> levels = [];

  String get label =>
      '${gender == 'male' ? 'Boys' : 'Girls'} ${ageLabel(ageMin, ageMax)}';
}

/// "18", "19 & over", "10 & under", "11-12".
String ageLabel(int min, int? max) {
  if (max == null) return '$min & over';
  if (min == 0) return '$max & under';
  if (min == max) return '$min';
  return '$min-$max';
}

/// What was read from a standards PDF.
class ParsedStandard {
  ParsedStandard({
    required this.title,
    required this.course,
    required this.levels,
    required this.tables,
    required this.cuts,
  });

  /// The first heading line of the PDF, e.g. "AGE BAND NATIONAL TIME
  /// STANDARD 2026" (empty when there's none).
  final String title;

  /// 'scm' or 'lcm' when the PDF says which, else null.
  final String? course;

  /// Every level, fastest first.
  final List<String> levels;
  final List<StandardTable> tables;
  final List<StandardCut> cuts;

  /// Tables that have fewer levels than the others.
  List<StandardTable> get shortTables => [
    for (final t in tables)
      if (t.levels.length < levels.length) t,
  ];

  /// Levels the PDF itself misprints, per table: "Boys 8 (AA)" when a
  /// level's time is slower than an easier level's, or far too fast.
  /// Those times are never used (see [soundLevels]).
  List<String> get misprints {
    final out = <String>[];
    for (final t in tables) {
      final bad = <String>{};
      for (final e in t.events.nonNulls.toSet()) {
        final times = {
          for (final c in cuts)
            if (c.gender == t.gender &&
                c.ageMin == t.ageMin &&
                c.stroke == e.stroke &&
                c.distance == e.distance)
              c.level: c.timeCs,
        };
        final order = [
          for (final l in levels)
            if (times.containsKey(l)) l,
        ];
        final sound = soundLevels(order, times);
        bad.addAll(order.where((l) => !sound.contains(l)));
      }
      if (bad.isNotEmpty) {
        out.add('${t.label} (${levels.where(bad.contains).join(', ')})');
      }
    }
    return out;
  }

  /// Single ages between the youngest and oldest table that no table
  /// covers (for boys or girls).
  List<String> get missingAges {
    final out = <String>[];
    for (final g in ['male', 'female']) {
      final ts = [
        for (final t in tables)
          if (t.gender == g) t,
      ];
      if (ts.isEmpty) continue;
      final lo = ts.map((t) => t.ageMin).reduce((a, b) => a < b ? a : b);
      final hi = ts
          .map((t) => t.ageMax ?? t.ageMin)
          .reduce((a, b) => a > b ? a : b);
      for (var age = lo; age <= hi; age++) {
        final covered = ts.any(
          (t) => age >= t.ageMin && (t.ageMax == null || age <= t.ageMax!),
        );
        if (!covered) out.add('${g == 'male' ? 'Boys' : 'Girls'} $age');
      }
    }
    return out;
  }
}

final _genderWord = RegExp(
  r'\b(BOYS|GIRLS|MEN|WOMEN|MALE|FEMALE|MALES|FEMALES)\b',
  caseSensitive: false,
);
final _ageAfterGender = RegExp(
  r'\s*[-–_]?\s*(\d{1,2}(\s*[-–]\s*\d{1,2})?(\s*(&|AND)?\s*(OVER|UNDER|OLDER|\+|O\b|U\b))?)?',
  caseSensitive: false,
);
final _ageAfterGender1 = RegExp(r'\s*[-–_]?\s*\d');

/// True when [text] starts with an event such as "50FR" or " 100 FREE".
bool _startsWithEvent(String text) {
  final m = _eventToken.matchAsPrefix(text.trimLeft());
  return m != null &&
      const [25, 50, 100, 200, 400, 800, 1500].contains(int.parse(m[1]!));
}

final _eventToken = RegExp(
  r'(\d{2,4})\s*(FR|FREE|FS|BK|BACK|BR|BREAST|BRST|BU|FL|FLY|BF|IM)\b',
  caseSensitive: false,
);
final _timeToken = RegExp(r'^\d{1,2}(:\d{2})?[.,](\d{1,2})$');

/// How many digits most times have after the point (1 for "00:23.2",
/// 2 for "23.20"), from the times that stand on their own.
int _usualDecimals(List<String> lines) {
  final counts = [0, 0, 0];
  for (final l in lines) {
    for (final t in l.trim().split(RegExp(r'\s+'))) {
      final m = _timeToken.firstMatch(t);
      if (m != null) counts[m[2]!.length]++;
    }
  }
  return counts[1] > counts[2] ? 1 : 2;
}

/// Splits the times of one row, also when two are run together.
/// Null when the text holds anything other than times and blanks.
List<String>? _splitTimes(String text, int decimals) {
  final piece = RegExp(
    '\\s*(\\d{1,2}:\\d{2}[.,]\\d{$decimals}|\\d{1,3}[.,]\\d{$decimals}'
    '|-+|—|–|NT|N/A|NA|X)(?=\\s|\\d|\$)',
    caseSensitive: false,
  );
  final out = <String>[];
  var at = 0;
  while (at < text.length) {
    if (text.substring(at).trim().isEmpty) break;
    final m = piece.matchAsPrefix(text, at);
    if (m == null || m.end == at) return null;
    out.add(m[1]!);
    at = m.end;
  }
  return out.any((t) => RegExp(r'\d').hasMatch(t)) ? out : null;
}

String? _stroke(String code) => switch (code.toUpperCase()) {
  'FR' || 'FREE' || 'FS' => 'free',
  'BK' || 'BACK' => 'back',
  'BR' || 'BREAST' || 'BRST' => 'breast',
  'BU' || 'FL' || 'FLY' || 'BF' => 'fly',
  'IM' => 'im',
  _ => null,
};

/// The events a time can be entered for (same list as the database).
bool isSwimEvent(String stroke, int distance, String course) =>
    switch (stroke) {
      'free' => const [50, 100, 200, 400, 800, 1500].contains(distance),
      'im' =>
        distance == 200 ||
            distance == 400 ||
            (distance == 100 && course == 'scm'),
      _ => const [50, 100, 200].contains(distance),
    };

/// Reads the age from the text between "BOYS" and the first event:
/// "-18", " 19&OVER", "10 & UNDER", "11-12", "13-14 YEARS". Null when
/// there's no age (an "open" table for every age).
(int, int?)? _ages(String text) {
  final t = text.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  final nums = [for (final m in RegExp(r'\d+').allMatches(t)) int.parse(m[0]!)];
  if (nums.isEmpty) return null;
  if (RegExp(r'OVER|\+|OLDER|ABOVE').hasMatch(t)) return (nums.first, null);
  if (RegExp(r'UNDER|BELOW|YOUNGER|&\s*U\b|\bU\b').hasMatch(t)) {
    return (0, nums.first);
  }
  if (nums.length >= 2) return (nums[0], nums[1]);
  return (nums.first, nums.first);
}

/// Reads a time standards PDF's text (as the app's PDF reader gives it).
/// Course: 'scm'/'lcm' from the text or [fileName] if they say which.
ParsedStandard parseTimeStandards(String text, {String fileName = ''}) {
  final lines = text.split('\n');
  final decimals = _usualDecimals(lines);
  final tables = <StandardTable>[];
  final cuts = <StandardCut>[];
  final levels = <String>[];
  var title = '';
  StandardTable? current;
  var openAge = (0, null as int?); // from a line like "19 YEARS OLD AND OVER"

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    final g = _genderWord.firstMatch(line);
    // Some PDFs print only the age above each table ("18  50FR 100FR"),
    // boys first and girls second (the gender may be a picture).
    final ageOnly = g == null && RegExp(r'^\d').hasMatch(line);
    final start = g?.end ?? 0;
    // The age right after "BOYS"/"GIRLS": "-18", " 19&OVER", "11-12",
    // "10 & UNDER". Read on its own so it can't run into the first
    // event when the PDF reader leaves no space ("BOYS-1850FR").
    var ageMatch = g == null && !ageOnly
        ? null
        : _ageAfterGender.matchAsPrefix(line, start);
    // "BOYS-950FR": a one-digit age stuck to "50FR", not age 95.
    if (ageMatch != null &&
        !_startsWithEvent(line.substring(ageMatch.end)) &&
        _startsWithEvent(line.substring(ageMatch.end - 1))) {
      ageMatch = _ageAfterGender1.matchAsPrefix(line, start) ?? ageMatch;
    }
    final rest = ageMatch == null ? '' : line.substring(ageMatch.end);
    final events = _eventToken.allMatches(rest).toList();
    final ageText = ageMatch == null
        ? ''
        : '${ageMatch[0]} ${rest.substring(0, events.isEmpty ? 0 : events.first.start)}';
    final readAges = _ages(ageText);
    if ((g != null || readAges != null) && events.length >= 2) {
      final String gender;
      if (g != null) {
        final word = g[1]!.toUpperCase();
        gender = const {'BOYS', 'MEN', 'MALE', 'MALES'}.contains(word)
            ? 'male'
            : 'female';
      } else if (current != null &&
          current.ageMin == readAges!.$1 &&
          current.ageMax == readAges.$2) {
        // The second table of the same age.
        gender = current.gender == 'male' ? 'female' : 'male';
      } else {
        gender = tables.isEmpty ? 'male' : tables.first.gender;
      }
      final ages = readAges ?? openAge;
      current = StandardTable(gender, ages.$1, ages.$2, [
        for (final e in events)
          if (_stroke(e[2]!) case final s?)
            SwimEvent(s, int.parse(e[1]!))
          else
            null,
      ]);
      tables.add(current);
      continue;
    }

    // A level row: a word, then only times (or blanks). Times are found
    // one by one, because the phone's PDF reader can run two times
    // together ("01:54.104:00.2") when the columns are tight.
    final first = RegExp(r'^(\S+)\s+(.*)$').firstMatch(line);
    final values = first == null || RegExp(r'\d').hasMatch(first[1]!)
        ? null
        : _splitTimes(first[2]!, decimals);
    if (values != null && current != null) {
      final level = first![1]!.toUpperCase();
      if (values.length != current.events.length) continue;
      if (!current.levels.contains(level)) current.levels.add(level);
      if (!levels.contains(level)) levels.add(level);
      for (var i = 0; i < values.length; i++) {
        final e = current.events[i];
        final cs = parseSwimTime(values[i]);
        if (e == null || cs == null || cs <= 0) continue;
        cuts.add(
          StandardCut(
            gender: current.gender,
            ageMin: current.ageMin,
            ageMax: current.ageMax,
            stroke: e.stroke,
            distance: e.distance,
            level: level,
            timeCs: cs,
          ),
        );
      }
      continue;
    }

    // Not a table line: a title, or "19 YEARS OLD AND OVER".
    if (title.isEmpty && RegExp('[A-Za-z]{3}').hasMatch(line)) title = line;
    if (RegExp(
      r'\d+\s*(YEARS?|YRS?)?.*(OVER|UNDER)',
      caseSensitive: false,
    ).hasMatch(line)) {
      openAge = _ages(line) ?? openAge;
    }
  }

  final hay = '$fileName ${lines.take(5).join(' ')}'.toUpperCase();
  String? course;
  if (RegExp(r'\bSCM\b|SHORT COURSE|\bSC\b|\b25\s*M\b').hasMatch(hay)) {
    course = 'scm';
  }
  if (RegExp(r'\bLCM\b|LONG COURSE|\bLC\b|\b50\s*M\b').hasMatch(hay)) {
    course = course == null ? 'lcm' : null; // both named: let the coach pick
  }

  return ParsedStandard(
    title: title,
    course: course,
    levels: levels,
    tables: tables,
    cuts: cuts,
  );
}

/// One standard's cuts for one swimmer, as the database sends them.
class SwimmerStandard {
  SwimmerStandard(this.id, this.name, this.course, this.levels);
  final String id;
  final String name;
  final String course;
  final List<String> levels; // fastest first
  final List<StandardCut> cuts = [];

  /// Groups the rows of swimmer_standard_cuts by standard.
  static List<SwimmerStandard> fromRows(
    List<Map<String, dynamic>> rows,
    String gender,
  ) {
    final byId = <String, SwimmerStandard>{};
    for (final r in rows) {
      final s = byId.putIfAbsent(
        r['standard_id'] as String,
        () => SwimmerStandard(
          r['standard_id'] as String,
          r['standard_name'] as String,
          r['course'] as String,
          List<String>.from(r['levels'] as List),
        ),
      );
      s.cuts.add(
        StandardCut(
          gender: gender,
          ageMin: r['age_min'] as int,
          ageMax: r['age_max'] as int?,
          stroke: r['stroke'] as String,
          distance: r['distance'] as int,
          level: r['level'] as String,
          timeCs: r['time_cs'] as int,
        ),
      );
    }
    return byId.values.toList();
  }
}

/// Where one time sits in one standard.
class StandardMark {
  const StandardMark({
    required this.standardName,
    required this.level,
    required this.nextLevel,
    required this.nextTimeCs,
    required this.dropCs,
  });

  final String standardName;

  /// The fastest level the time reaches, or null when it reaches none.
  final String? level;

  /// The next faster level (the slowest level when none is reached yet),
  /// or null when the time already reaches the top level.
  final String? nextLevel;
  final int? nextTimeCs;

  /// How much faster the swimmer needs to go for [nextLevel], in
  /// hundredths.
  final int? dropCs;
}

/// The swimmer's age for a swim: their age on Dec 31 of that year.
int seasonAge(DateTime birthDate, DateTime swimDate) =>
    swimDate.year - birthDate.year;

/// The levels of [order] (fastest first) whose times make sense: each
/// level must be as slow as, or slower than, the one before it. The
/// national PDF prints age 8 AA as "39:43.29" for a 50 Free, between AAA
/// 46.68 and A 49.63; without this every 8-year-old would reach AA.
/// Keeps as many levels as possible, and the faster ones in a draw.
List<String> soundLevels(List<String> order, Map<String, int> times) {
  // best[i]: the longest run of levels that starts at i.
  final best = List.filled(order.length, 1);
  final next = List.filled(order.length, -1);
  for (var i = order.length - 1; i >= 0; i--) {
    for (var j = i + 1; j < order.length; j++) {
      if (times[order[j]]! >= times[order[i]]! && best[j] + 1 > best[i]) {
        best[i] = best[j] + 1;
        next[i] = j;
      }
    }
  }
  var at = -1;
  for (var i = 0; i < order.length; i++) {
    if (at < 0 || best[i] > best[at]) at = i;
  }
  final out = <String>[];
  for (; at >= 0; at = next[at]) {
    out.add(order[at]);
  }
  return out;
}

/// The level [timeCs] reaches in [standard] for this event and age, and
/// what the next level needs. Null when the standard has no times for
/// that event and age.
StandardMark? markFor(
  SwimmerStandard standard,
  SwimEvent event,
  int age,
  int timeCs,
) {
  final times = <String, int>{
    for (final c in standard.cuts)
      if (c.stroke == event.stroke &&
          c.distance == event.distance &&
          c.coversAge(age))
        c.level: c.timeCs,
  };
  if (times.isEmpty) return null;
  final order = soundLevels([
    for (final l in standard.levels)
      if (times.containsKey(l)) l,
  ], times);
  String? reached;
  var index = order.length;
  for (var i = 0; i < order.length; i++) {
    if (timeCs <= times[order[i]]!) {
      reached = order[i];
      index = i;
      break;
    }
  }
  final next = index > 0 ? order[index - 1] : null;
  return StandardMark(
    standardName: standard.name,
    level: reached,
    nextLevel: next,
    nextTimeCs: next == null ? null : times[next],
    dropCs: next == null ? null : timeCs - times[next]!,
  );
}

/// Marks for one best time from every standard for its course.
List<StandardMark> marksForTime(
  List<SwimmerStandard> standards,
  String course,
  SwimEvent event,
  DateTime birthDate,
  DateTime swimDate,
  int timeCs,
) => [
  for (final s in standards)
    if (s.course == course)
      ?markFor(s, event, seasonAge(birthDate, swimDate), timeCs),
];

/// Ages (of the given swims) that [standard] has no times for, smallest
/// first, e.g. [12] when the PDF skips the age 12 table.
List<int> agesWithoutCuts(
  SwimmerStandard standard,
  DateTime birthDate,
  Iterable<DateTime> swimDates,
) {
  final ages = {for (final d in swimDates) seasonAge(birthDate, d)};
  return [
    for (final a in ages)
      if (!standard.cuts.any((c) => c.coversAge(a))) a,
  ]..sort();
}
