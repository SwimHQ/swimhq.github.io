/// Reads the text of a Hy-Tek Meet Manager results PDF and picks out
/// every swim: who swam (name, age, team), the event, and the final time,
/// and for relays the team, time and the swimmers in order. Diving and
/// yard events are left out, as are swims with no time (NS, DNF,
/// scratches). Disqualified swims (DQ) are kept apart in
/// [HytekMeet.dqSwims], for the Meet report only.
///
/// The text comes from web/pdf_text.js, one printed line per line (with
/// side-by-side columns already put one after the other).
library;

import 'dart:convert' show jsonDecode;

import 'models.dart' show relayEventName, relayLegs, relayStroke;

/// One swim read from the results.
class HytekSwim {
  HytekSwim({
    required this.lastName,
    required this.firstName,
    required this.age,
    required this.team,
    required this.gender,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.timeCs,
    required this.eventTitle,
    this.birthDate,
    this.meetName,
    this.date,
    this.seedCs,
    this.place,
    this.division,
    this.eventGroup,
    this.dq = false,
  });

  /// As printed: "Dela Cruz, Maria Luisa" gives lastName "Dela Cruz" and
  /// firstName "Maria Luisa". When the report prints "Maria Dela Cruz"
  /// (no comma), the last word is taken as the last name.
  final String lastName;
  final String firstName;
  final int? age;
  final String team;

  /// 'male', 'female', or null for mixed events.
  final String? gender;

  /// 'lcm' or 'scm', or null when the report doesn't say.
  final String? course;
  final String stroke; // free, back, breast, fly, im
  final int distance;

  /// The time swum. 0 for a DQ swim (see [dq]).
  final int timeCs;

  /// True when the swimmer was disqualified (DQ): there is no time, and
  /// nothing is worked out from it. Such swims are only in
  /// [HytekMeet.dqSwims], never in [HytekMeet.swims].
  final bool dq;

  /// The seed (entry) time printed before the time swum, when there is
  /// one in the same course. Null for NT or when the report has none.
  final int? seedCs;

  /// The place printed at the start of the line (1 = first), for a final
  /// or timed final. Null for heats/prelims, exhibition swims ("---") and
  /// Top Times reports. A tie prints "*3": that is place 3.
  final int? place;

  /// The division the place is in, when the results split an event into
  /// "A - Division", "B - Division"... (one letter). Null when they don't.
  final String? division;

  /// Who the event was for, as printed before the distance: "Women
  /// 11-12", "Boys 8 & Under". Null when the event line has nothing there.
  final String? eventGroup;

  /// The event line as printed, e.g. "Event 12 Girls 11-12 100 LC Meter
  /// Butterfly", for showing the coach.
  final String eventTitle;

  /// Only in a Top Times report: the birthday it prints.
  final DateTime? birthDate;

  /// Only in a Top Times report, where every time comes from its own
  /// meet: that meet and the day of the swim.
  final String? meetName;
  final DateTime? date;

  /// "Maria Luisa Dela Cruz".
  String get displayName => '$firstName $lastName'.trim();

  /// The name the way it is matched and remembered ("maria luisa dela cruz").
  String get nameKey => nameKeyOf(firstName, lastName);
}

/// One swimmer on a relay team, as printed ("Villasi, Marcus 15").
class HytekLeg {
  HytekLeg(this.leg, this.lastName, this.firstName, this.age);
  final int leg; // 1 = first swimmer
  final String lastName;
  final String firstName;
  final int? age;
  String get displayName => '$firstName $lastName'.trim();
  String get nameKey => nameKeyOf(firstName, lastName);
}

/// One relay swim read from the results.
class HytekRelay {
  HytekRelay({
    required this.team,
    required this.letter,
    required this.gender,
    required this.ageGroup,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.legDistance,
    required this.timeCs,
    required this.eventTitle,
    required this.legs,
    this.meetName,
    this.date,
  });

  final String team;

  /// Only in a Relay Top Times report, where every relay comes from its
  /// own meet: that meet and the day of the swim.
  final String? meetName;
  final DateTime? date;

  /// The club's A, B, ... team in that event.
  final String letter;

  /// 'male', 'female' or 'mixed'.
  final String gender;

  /// As printed, e.g. "11 & Under", "15-17", or "" when none.
  final String ageGroup;
  final String? course;

  /// free, medley, back, breast or fly.
  final String stroke;

  /// The whole relay (200 for 4 x 50).
  final int distance;
  final int legDistance;
  final int timeCs;
  final String eventTitle;

  /// The swimmers in order. Empty when the PDF doesn't list them.
  final List<HytekLeg> legs;

  /// "4x50 Medley Relay".
  String get label => relayEventName(stroke, distance, legDistance);
}

/// Everything read from one results PDF.
class HytekMeet {
  HytekMeet({
    required this.meetName,
    required this.startDate,
    this.endDate,
    required this.dateIsGuess,
    required this.swims,
    this.dqSwims = const [],
    this.relays = const [],
    required this.skippedEvents,
    this.isTopTimes = false,
    this.isSeasonal = false,
  });

  final String? meetName;
  final DateTime? startDate;

  /// The last day, for a meet over several days ("11/15/2026 to
  /// 11/17/2026"). Null for a one-day meet.
  final DateTime? endDate;

  /// True when the date could be read two ways (3/10/2026 is 10 March or
  /// 3 October), so the coach should check it.
  final bool dateIsGuess;
  final List<HytekSwim> swims;

  /// Disqualified swims (DQ), kept apart so nothing (best times, rankings,
  /// points) ever counts them. Only the Meet report lists them.
  final List<HytekSwim> dqSwims;
  final List<HytekRelay> relays;

  /// Event titles that were left out (yards, diving, ...).
  final List<String> skippedEvents;

  /// True for a Team Manager "Individual Top Times" report: each swimmer's
  /// best times, each from its own meet and date (see HytekSwim.meetName).
  /// [startDate] and [endDate] are then the oldest and newest swim.
  final bool isTopTimes;

  /// True for a Team Manager "Seasonal Spreadsheet Report": every swim of
  /// the season, meet by meet (isTopTimes is true too, as each swim has
  /// its own meet and date).
  final bool isSeasonal;

  /// The meets in a Seasonal report (or a Top Times report): each meet
  /// name with its date, in date order.
  List<({String name, DateTime date})> get meets {
    final seen = <String>{};
    final out = <({String name, DateTime date})>[];
    for (final s in swims) {
      if (s.meetName == null || s.date == null) continue;
      if (seen.add('${s.meetName}|${s.date}')) {
        out.add((name: s.meetName!, date: s.date!));
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// True when at least one swim has no course and the coach has to pick.
  bool get needsCourse =>
      swims.any((s) => s.course == null) || relays.any((r) => r.course == null);

  /// Each team in the file with how many swims it has, most swims first.
  List<MapEntry<String, int>> get teams {
    final counts = <String, int>{};
    for (final s in swims) {
      counts[s.team] = (counts[s.team] ?? 0) + 1;
    }
    for (final r in relays) {
      counts[r.team] = (counts[r.team] ?? 0) + 1;
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

/// A name reduced to plain lowercase letters and single spaces, for
/// comparing: accents, dots, hyphens and capitals don't count.
String normalizeName(String s) {
  const accents = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'ã': 'a',
    'å': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'ö': 'o',
    'õ': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ñ': 'n',
    'ç': 'c',
  };
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    final c = accents[ch] ?? ch;
    if (RegExp(r'[a-z]').hasMatch(c)) {
      out.write(c);
    } else if (c == ' ' || c == '-' || c == '.' || c == '\'') {
      out.write(' ');
    }
    // Anything else (stray accent marks, digits) is dropped.
  }
  return out.toString().trim().replaceAll(RegExp(r'\s+'), ' ');
}

String nameKeyOf(String first, String last) => normalizeName('$first $last');

/// A team name for comparing ("XS Swim Club " -> "xs swim club").
String normalizeTeam(String s) =>
    s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

/// True when [printed] (a team as printed in the results) is one of the
/// club's [teamNames]. Long team names are often cut short in the PDF
/// ("Nueva Ecija Baby Sharks Swimmi"), so a cut-off start counts too.
bool isOurTeam(String printed, Iterable<String> teamNames) {
  final p = normalizeTeam(printed);
  if (p.isEmpty) return false;
  for (final t in teamNames) {
    final n = normalizeTeam(t);
    if (n.isEmpty) continue;
    if (n == p) return true;
    if (p.length >= 12 && n.startsWith(p)) return true;
  }
  return false;
}

// ---- Reading ---------------------------------------------------------

final _eventRe = RegExp(
  r'(?:^|\()\s*(?:Event\s+|#\s*)(\d+)[A-Z]?\s+(.*)$',
  caseSensitive: false,
);
final _distanceRe = RegExp(
  r'(\d+)\s*(?:x\s*\d+\s*)?(LC|SC|L\.C\.|S\.C\.)?\s*(Meters?|Metres?|M\b|LCM|SCM|Yards?|Y\b)',
  caseSensitive: false,
);
// A time, maybe with a mark before it (x = exhibition, J = judged) and
// marks after it: the course letter Hy-Tek sometimes adds (L, S, Y), then
// record and qualifying marks ("53.93R" = meet record, "1:05.21q",
// "29.10*", "30.02AA"). Those marks don't change the time.
final _timeRe = RegExp(
  r'^[xXJj*]?((\d{1,2}):)?(\d{1,2})\.(\d{2})([LSYlsy]?)'
  r'(?:[A-Za-z*#!$^&+@%]{1,4})?$',
);
final _statusRe = RegExp(
  r'^(DQ|DSQ|NS|DNS|DNF|SCR|DFS|DNC|NP|NT|X?DQ)$',
  caseSensitive: false,
);
final _dqRe = RegExp(r'^X?(DQ|DSQ)$', caseSensitive: false);
final _placeRe = RegExp(r'^(\*?\d{1,3}|-{1,3})$');
final _ageRe = RegExp(r'^\d{1,2}$');
final _prelimsRe = RegExp(
  r'^(Preliminaries|Prelims?|Heats|Semi-?finals?|Swim-?offs?)\b',
  caseSensitive: false,
);
final _finalsRe = RegExp(
  r'^([A-Z]\s*-\s*)?(Timed\s+)?(Championship\s+|Consolation\s+)?Finals?\s*$',
  caseSensitive: false,
);
final _divisionRe = RegExp(r'^([A-Z])\s*-\s*Division\b', caseSensitive: false);
final _meetRe = RegExp(
  r'^(.*\S)\s+-\s+(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})'
  r'(?:\s+to\s+(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4}))?\s*$',
  caseSensitive: false,
);

class _Event {
  _Event(
    this.title,
    this.gender,
    this.course,
    this.stroke,
    this.distance, {
    this.relay = false,
    this.legDistance = 0,
    this.ageGroup = '',
  });
  final String title;
  final String? gender;
  final String? course;
  final String stroke;
  final int distance;
  final bool relay;
  final int legDistance;
  final String ageGroup;
}

/// Reads the event line. Returns null for an event that isn't a swim in
/// metres (the caller then skips its rows), and also sets [skipped] to
/// the title in that case.
_Event? _readEvent(String number, String rest, void Function(String) skipped) {
  var body = rest.trim();
  if (body.endsWith(')')) body = body.substring(0, body.length - 1).trim();
  final title = 'Event $number $body';
  final lower = body.toLowerCase();
  final relay = lower.contains('relay');
  if (lower.contains('diving')) {
    skipped(title);
    return null;
  }
  final d = _distanceRe.firstMatch(body);
  if (d == null) {
    skipped(title);
    return null;
  }
  final unit = d.group(3)!.toLowerCase();
  if (unit.startsWith('y')) {
    skipped(title);
    return null;
  }
  String? course;
  final cc = (d.group(2) ?? '').toLowerCase().replaceAll('.', '');
  if (cc == 'lc' || unit == 'lcm') course = 'lcm';
  if (cc == 'sc' || unit == 'scm') course = 'scm';

  final after = body.substring(d.end).toLowerCase();
  String? stroke;
  if (relay && RegExp(r'\bmedley\b').hasMatch(after)) {
    stroke = 'medley';
  } else if (RegExp(r'\b(im|i\.m\.|individual medley|medley)\b')
      .hasMatch(after)) {
    stroke = 'im';
  } else if (RegExp(r'\bback').hasMatch(after)) {
    stroke = 'back';
  } else if (RegExp(r'\bbreast').hasMatch(after)) {
    stroke = 'breast';
  } else if (RegExp(r'\b(fly|butterfly)').hasMatch(after)) {
    stroke = 'fly';
  } else if (RegExp(r'\bfree').hasMatch(after)) {
    stroke = 'free';
  }
  if (stroke == null) {
    skipped(title);
    return null;
  }
  // There are no back, breast or fly relays: a PDF that says
  // "Backstroke Relay" means a medley relay.
  if (relay && stroke != 'free') stroke = relayStroke(stroke);
  final before = body.substring(0, d.start).toLowerCase();
  String? gender;
  final genderRe = RegExp(
    r'\b(girls|women|female|ladies|boys|men|male|mixed)\b',
  );
  final g = genderRe.firstMatch(before)?.group(1);
  if (g == 'mixed') {
    gender = 'mixed';
  } else if (g != null) {
    gender = const {'boys', 'men', 'male'}.contains(g) ? 'male' : 'female';
  }
  if (!relay) {
    if (gender == 'mixed') gender = null;
    // "Women 11-12", "Boys 8 & Under": the words before the distance.
    final group = body
        .substring(0, d.start)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return _Event(
      title,
      gender,
      course,
      stroke,
      int.parse(d.group(1)!),
      ageGroup: group,
    );
  }
  // "4x50" or "4 X 50m" gives the legs; else the 200 is the whole relay.
  final x = RegExp(r'(\d)\s*x\s*(\d+)', caseSensitive: false).firstMatch(body);
  final legs = x == null ? 4 : int.parse(x.group(1)!);
  final legDistance = x == null
      ? int.parse(d.group(1)!) ~/ 4
      : int.parse(x.group(2)!);
  // The age group sits between the gender word and the distance.
  final end = x != null && x.start < d.start ? x.start : d.start;
  var ageGroup = body
      .substring(0, end)
      .replaceAll(RegExp(genderRe.pattern, caseSensitive: false), ' ')
      .trim();
  ageGroup = ageGroup.replaceAll(RegExp(r'\s+'), ' ');
  return _Event(
    title,
    gender ?? 'mixed',
    course,
    stroke,
    legs * legDistance,
    relay: true,
    legDistance: legDistance,
    ageGroup: ageGroup,
  );
}

/// A time token in hundredths, or null if [token] isn't a time.
/// Returns the course letter Hy-Tek sometimes puts after a time
/// ("29.84L") through [courseOut].
int? _readTime(String token, [void Function(String?)? courseOut]) {
  final m = _timeRe.firstMatch(token);
  if (m == null) return null;
  final minutes = int.tryParse(m.group(2) ?? '0') ?? 0;
  final seconds = int.parse(m.group(3)!);
  final hundredths = int.parse(m.group(4)!);
  if (seconds >= 60 && minutes > 0) return null;
  final letter = (m.group(5) ?? '').toUpperCase();
  courseOut?.call(
    letter == 'L'
        ? 'lcm'
        : letter == 'S'
        ? 'scm'
        : null,
  );
  return minutes * 6000 + seconds * 100 + hundredths;
}

bool _isTimeOrStatus(String t) =>
    _timeRe.hasMatch(t) || _statusRe.hasMatch(t) || t.toUpperCase() == 'NT';

/// Reads one result row ("3 Dela Cruz, Maria 12 XS Swim Club 1:05.00
/// 1:04.32 A 16"). Returns null when the line isn't a swim with a time.
HytekSwim? _readRow(
  String line,
  _Event event, {
  bool prelims = false,
  String? division,
}) {
  final tokens = line.trim().split(RegExp(r'\s+'));
  var i = 0;
  int? place;
  if (tokens.isNotEmpty && _placeRe.hasMatch(tokens[0])) {
    i = 1;
    if (!prelims) place = int.tryParse(tokens[0].replaceAll('*', ''));
    if (place != null && place <= 0) place = null;
  }
  if (i >= tokens.length || !RegExp(r'^[A-Za-zÀ-ÿ]').hasMatch(tokens[i])) {
    return null;
  }
  // The name runs up to the age.
  final nameStart = i;
  while (i < tokens.length && !_ageRe.hasMatch(tokens[i])) {
    if (_isTimeOrStatus(tokens[i])) return null;
    i++;
  }
  if (i >= tokens.length || i == nameStart) return null;
  final name = tokens.sublist(nameStart, i).join(' ');
  final age = int.parse(tokens[i]);
  i++;
  // The team runs up to the first time (or NT / DQ / NS).
  final teamStart = i;
  while (i < tokens.length && !_isTimeOrStatus(tokens[i])) {
    i++;
  }
  final team = tokens.sublist(teamStart, i).join(' ');
  if (team.isEmpty) return null;
  final rest = tokens.sublist(i);
  // Disqualified: kept (with its seed, if printed) for the Meet report.
  final dq = rest.any(_dqRe.hasMatch);
  // No time swum: no-show, scratched, ...
  if (!dq &&
      rest.any((t) => _statusRe.hasMatch(t) && t.toUpperCase() != 'NT')) {
    return null;
  }
  // The last time on the line is the time swum (the ones before it are
  // the entry/seed and prelim times).
  int? time;
  String? timeCourse;
  // The first time-or-NT column, when there's more than one: the seed.
  int? seed;
  String? seedCourse;
  var columns = 0;
  for (final t in rest) {
    String? c;
    final v = _readTime(t, (x) => c = x);
    if (v != null) {
      if (columns == 0) {
        seed = v;
        seedCourse = c;
      }
      columns++;
      time = v;
      timeCourse = c;
    } else if (t.toUpperCase() == 'NT') {
      columns++;
    }
  }
  if (dq) {
    // The only time printed before "DQ" is the seed.
    final split = _splitName(name);
    if (split == null) return null;
    final dqCourse = event.course ?? seedCourse;
    final sameCourse =
        seedCourse == null || dqCourse == null || seedCourse == dqCourse;
    return HytekSwim(
      lastName: split.$1,
      firstName: split.$2,
      age: age,
      team: team,
      gender: event.gender,
      course: dqCourse,
      stroke: event.stroke,
      distance: event.distance,
      timeCs: 0,
      eventTitle: event.title,
      seedCs: seed != null && seed > 0 && sameCourse ? seed : null,
      eventGroup: event.ageGroup.isEmpty || event.ageGroup.length > 40
          ? null
          : event.ageGroup,
      dq: true,
    );
  }
  if (time == null || time <= 0) return null;
  final course = event.course ?? timeCourse;
  if (columns < 2 ||
      seed == null ||
      seed <= 0 ||
      (seedCourse != null && course != null && seedCourse != course)) {
    seed = null;
  }

  final split = _splitName(name);
  if (split == null) return null;
  return HytekSwim(
    lastName: split.$1,
    firstName: split.$2,
    age: age,
    team: team,
    gender: event.gender,
    course: course,
    stroke: event.stroke,
    distance: event.distance,
    timeCs: time,
    eventTitle: event.title,
    seedCs: seed,
    place: place,
    division: place == null ? null : division,
    eventGroup: event.ageGroup.isEmpty || event.ageGroup.length > 40
        ? null
        : event.ageGroup,
  );
}

/// "Dela Cruz, Maria" -> ("Dela Cruz", "Maria"), tidied.
(String, String)? _splitName(String name) {
  String last, first;
  if (name.contains(',')) {
    // "Sy, II, Arvin Gian": the II (Jr, III, ...) belongs to the last name.
    final parts = [for (final p in name.split(',')) p.trim()]
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return null;
    final suffix = RegExp(r'^(jr|sr|ii|iii|iv|v)\.?$', caseSensitive: false);
    last = parts.first;
    final firstParts = <String>[];
    for (final p in parts.skip(1)) {
      if (suffix.hasMatch(p)) {
        last = '$last $p';
      } else {
        firstParts.add(p);
      }
    }
    first = firstParts.join(' ');
  } else {
    final parts = name.split(' ');
    last = parts.last;
    first = parts.sublist(0, parts.length - 1).join(' ');
  }
  if (last.isEmpty) return null;
  return (_tidy(last), _tidy(first));
}

/// Reads a relay row ("1 XSSJ A 2:08.93" or "6 XS Swim Club A NT
/// 3:09.01 8"). Null when it isn't one with a time.
HytekRelay? _readRelayRow(String line, _Event event) {
  final tokens = line.trim().split(RegExp(r'\s+'));
  if (tokens.length < 3 || !_placeRe.hasMatch(tokens[0])) return null;
  if (!RegExp(r'^[A-Za-zÀ-ÿ]').hasMatch(tokens[1])) return null;
  var j = 1;
  while (j < tokens.length && !_isTimeOrStatus(tokens[j])) {
    j++;
  }
  if (j >= tokens.length) return null;
  final rest = tokens.sublist(j);
  if (rest.any((t) => _statusRe.hasMatch(t) && t.toUpperCase() != 'NT')) {
    return null;
  }
  var teamEnd = j;
  var letter = 'A';
  if (j - 1 > 1 && RegExp(r'^[A-Z]$').hasMatch(tokens[j - 1])) {
    letter = tokens[j - 1];
    teamEnd = j - 1;
  }
  final team = tokens.sublist(1, teamEnd).join(' ');
  if (team.isEmpty) return null;
  int? time;
  String? timeCourse;
  for (final t in rest) {
    String? c;
    final v = _readTime(t, (x) => c = x);
    if (v != null) {
      time = v;
      timeCourse = c;
    }
  }
  if (time == null || time <= 0) return null;
  // An X before the time is an exhibition swim: it doesn't count.
  if (rest.any((t) => RegExp(r'^[xX]\d').hasMatch(t))) return null;
  return HytekRelay(
    team: team,
    letter: letter,
    gender: event.gender ?? 'mixed',
    ageGroup: event.ageGroup,
    course: event.course ?? timeCourse,
    stroke: event.stroke,
    distance: event.distance,
    legDistance: event.legDistance,
    timeCs: time,
    eventTitle: event.title,
    legs: [],
  );
}

final _legRe = RegExp(
  r"(?:(\d)\)\s*)?([A-Za-zÀ-ÿ][A-Za-zÀ-ÿ.'\- ]*,[A-Za-zÀ-ÿ.'\-, ]+?)\s+[MWFB]?(\d{1,2})(?=\s|$)",
);

/// The relay swimmers on a line under a relay ("Villasi, Marcus 15
/// Ramirez, Santiago 17", or "1) Villasi, Marcus 15 2) ...").
List<(int?, String, String, int)> _readLegs(String line) => [
  for (final m in _legRe.allMatches(line))
    if (_splitName(m.group(2)!.trim()) case final n?)
      (int.tryParse(m.group(1) ?? ''), n.$1, n.$2, int.parse(m.group(3)!)),
];

/// "DE Leon" -> "De Leon", "SY" -> "Sy"; "de Castro" and "McDonald" stay.
String _tidy(String s) => s
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) {
      final letters = w.replaceAll(RegExp(r'[^A-Za-z]'), '');
      if (RegExp(r'^(II|III|IV)\.?$').hasMatch(w)) return w;
      if (letters.length > 1 && letters == letters.toUpperCase()) {
        return w[0] + w.substring(1).toLowerCase();
      }
      return w;
    })
    .join(' ');

DateTime? _date(int a, int b, int y, {required bool dayFirst}) {
  if (y < 100) y += 2000;
  final day = dayFirst ? a : b;
  final month = dayFirst ? b : a;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final d = DateTime(y, month, day);
  return d.month == month ? d : null;
}

/// Reads a whole results PDF's text. [today] helps pick the date when it
/// could be read two ways.
HytekMeet parseHytekResults(String text, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final words = text.indexOf(seasonalWordsMarker);
  if (words >= 0) {
    final seasonal = parseSeasonalReport(
      text.substring(words + seasonalWordsMarker.length).trim(),
    );
    if (seasonal.swims.isNotEmpty) return seasonal;
  }
  final lines = text.split(RegExp(r'\r?\n'));
  if (lines
      .take(40)
      .any(
        (l) => RegExp(
          r'^\s*Individual Top Times',
          caseSensitive: false,
        ).hasMatch(l),
      )) {
    return parseTopTimes(text);
  }
  if (lines
      .take(40)
      .any(
        (l) => RegExp(r'^\s*Relay Top Times', caseSensitive: false).hasMatch(l),
      )) {
    return parseRelayTopTimes(text);
  }
  String? meetName;
  DateTime? date;
  DateTime? endDate;
  var dateIsGuess = false;
  final swims = <HytekSwim>[];
  final dqSwims = <HytekSwim>[];
  final relays = <HytekRelay>[];
  HytekRelay? relay; // the relay whose swimmers may follow
  final skipped = <String>[];
  _Event? event;
  var inEvent = false;
  String? pendingName; // a name that wrapped onto the next line
  // Heats or prelims: their places aren't the meet's places (no medals).
  var prelims = false;
  String? division; // "A - Division" -> 'A'

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    if (meetName == null &&
        !RegExp(r'HY-TEK|Licensed', caseSensitive: false).hasMatch(line)) {
      final m = _meetRe.firstMatch(line);
      if (m != null && !_eventRe.hasMatch(line)) {
        meetName = m.group(1)!.trim();
        final a = int.parse(m.group(2)!);
        final b = int.parse(m.group(3)!);
        final y = int.parse(m.group(4)!);
        final hasEnd = m.group(5) != null;
        final a2 = hasEnd ? int.parse(m.group(5)!) : a;
        final b2 = hasEnd ? int.parse(m.group(6)!) : b;
        final y2 = hasEnd ? int.parse(m.group(7)!) : y;
        // Hy-Tek prints dates the way the computer is set up: 21/11/2026
        // (day first) or 11/21/2026 (month first). Try both and keep the
        // ones that make sense (a real date, a meet of two weeks at most).
        final options = <(DateTime, DateTime)>[];
        for (final dayFirst in [true, false]) {
          final from = _date(a, b, y, dayFirst: dayFirst);
          final to = _date(a2, b2, y2, dayFirst: dayFirst);
          if (from == null || to == null) continue;
          final days = to.difference(from).inDays;
          if (days < 0 || days > 14) continue;
          if (options.any((o) => o.$1 == from && o.$2 == to)) continue;
          options.add((from, to));
        }
        if (options.isNotEmpty) {
          // Two readings possible: take the most recent one that isn't in
          // the future, and ask the coach to check.
          final past = options.where((o) => !o.$1.isAfter(now)).toList()
            ..sort((x, z) => z.$1.compareTo(x.$1));
          final pick = past.isNotEmpty ? past.first : options.first;
          date = pick.$1;
          endDate = pick.$2 == pick.$1 ? null : pick.$2;
          dateIsGuess = options.length > 1;
        }
        continue;
      }
    }

    final e = _eventRe.firstMatch(line);
    if (e != null && _distanceRe.hasMatch(e.group(2)!)) {
      final before = skipped.length;
      final previous = event;
      event = _readEvent(e.group(1)!, e.group(2)!, skipped.add);
      // The same event carried on to a new page keeps its section
      // (prelims or finals) and division.
      final sameEvent =
          previous != null && event != null && previous.title == event.title;
      // "(Event 12 ...)" at the top of a page repeats an event already
      // seen: don't list it twice.
      if (skipped.length > before && skipped.indexOf(skipped.last) < before) {
        skipped.removeLast();
      }
      inEvent = true;
      pendingName = null;
      relay = null;
      if (!sameEvent) {
        prelims = false;
        division = null;
      }
      continue;
    }
    if (!inEvent || event == null) continue;

    // Section lines inside an event: "Preliminaries", "A - Final",
    // "Timed Finals", "B - Division".
    if (_prelimsRe.hasMatch(line)) {
      prelims = true;
      continue;
    }
    if (_finalsRe.hasMatch(line)) {
      prelims = false;
      division = null;
      continue;
    }
    final div = _divisionRe.firstMatch(line);
    if (div != null) {
      prelims = false;
      division = div.group(1)!.toUpperCase();
      continue;
    }

    if (event.relay) {
      final r = _readRelayRow(line, event);
      if (r != null) {
        relays.add(r);
        relay = r;
        continue;
      }
      if (_placeRe.hasMatch(line.split(RegExp(r'\s+')).first)) {
        relay = null; // a relay without a time (DQ, NS): ignore its names
        continue;
      }
      final current = relay;
      if (current != null) {
        for (final leg in _readLegs(line)) {
          final n = leg.$1 ?? current.legs.length + 1;
          if (n < 1 || n > 8 || current.legs.any((l) => l.leg == n)) continue;
          current.legs.add(HytekLeg(n, leg.$2, leg.$3, leg.$4));
        }
        current.legs.sort((a, b) => a.leg.compareTo(b.leg));
      }
      continue;
    }

    var row = line;
    if (pendingName != null) {
      // "2 Ramirez, Santiago Emmanuel" then "17 XSSJ 1:03.78".
      if (RegExp(r'^\d{1,2}\s').hasMatch(line)) row = '$pendingName $line';
      pendingName = null;
    }
    final swim = _readRow(row, event, prelims: prelims, division: division);
    if (swim != null) {
      (swim.dq ? dqSwims : swims).add(swim);
      continue;
    }
    // A place and a name with nothing after it: the name wrapped.
    final toks = line.split(RegExp(r'\s+'));
    if (toks.length >= 2 &&
        _placeRe.hasMatch(toks[0]) &&
        line.contains(',') &&
        !toks.skip(1).any((t) => RegExp(r'\d').hasMatch(t))) {
      pendingName = line;
    }
  }
  return HytekMeet(
    meetName: meetName,
    startDate: date,
    endDate: endDate,
    dateIsGuess: dateIsGuess,
    swims: swims,
    dqSwims: dqSwims,
    relays: relays,
    skippedEvents: skipped,
  );
}

// ---- Top Times reports (Team Manager) -----------------------------------

/// True for the events the app keeps (the same list as is_swim_event in
/// the database): no 25s, no 100 IM in a long course pool, ...
bool isKeptEvent(String stroke, int distance, String course) =>
    switch (stroke) {
      'free' => const [50, 100, 200, 400, 800, 1500].contains(distance),
      'im' =>
        distance == 200 ||
            distance == 400 ||
            (distance == 100 && course == 'scm'),
      'back' || 'breast' || 'fly' => const [50, 100, 200].contains(distance),
      _ => false,
    };

// "Khalista Zoey Abulencia (10) 10/17/2014 W   XSSC"
final _ttSwimmerRe = RegExp(
  r'^(.+?)\s+\((\d{1,3})\)\s+(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})'
  r'(?:\s+([MWFmwf]))?(?:\s+(\S.*))?$',
);

// "1:16.21 L F 100 Free 11/21/2026 10ft Swim Challenge". After the course
// letter Team Manager may print L (relay lead-off) or S (a split).
final _ttSwimRe = RegExp(
  r'^([xX*]?)((?:\d{1,2}:)?\d{1,2}\.\d{2})\s+([LSY])(?:\s+([LS]))?'
  r'(?:\s+([PFS]))?\s+(\d{2,4})\s+(Free|Back|Breast|Fly|IM)\s+'
  r'(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\s*(.*)$',
  caseSensitive: false,
);

final _ttDateRe = RegExp(r'\b(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})\b');

/// "Christoff Von Edrich Ang" -> ("Ang", "Christoff Von Edrich"). The last
/// word is the last name, together with a "Dela", "De", "San", ... before
/// it, or a "Jr" / "III" after it.
(String, String)? _splitFullName(String name) {
  final parts = name.replaceAll(',', ' ').trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  var start = parts.length - 1;
  final suffix = RegExp(r'^(jr|sr|ii|iii|iv|v)\.?$', caseSensitive: false);
  if (suffix.hasMatch(parts[start]) && start > 1) start--;
  const particles = {
    'de',
    'dela',
    'del',
    'delos',
    'los',
    'la',
    'las',
    'san',
    'sta',
    'sto',
    'santa',
    'santo',
    'di',
    'da',
    'du',
    'le',
    'mac',
    'mc',
    'st',
  };
  while (start > 1 &&
      particles.contains(parts[start - 1].toLowerCase().replaceAll('.', ''))) {
    start--;
  }
  return (
    _tidy(parts.sublist(start).join(' ')),
    _tidy(parts.sublist(0, start).join(' ')),
  );
}

/// Reads a Team Manager "Individual Top Times" report: for each swimmer
/// (name, age, birthday, team) their best time in each event, each with
/// its own meet and date.
HytekMeet parseTopTimes(String text) {
  final lines = [for (final l in text.split(RegExp(r'\r?\n'))) l.trim()]
    ..removeWhere((l) => l.isEmpty);

  // Team Manager prints dates the way the computer is set up. Look at
  // every date in the report: a first number over 12 means day first,
  // a second number over 12 means month first (the usual).
  var dayFirstVotes = 0;
  var monthFirstVotes = 0;
  for (final l in lines) {
    for (final m in _ttDateRe.allMatches(l)) {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      if (a > 12 && b <= 12) dayFirstVotes++;
      if (b > 12 && a <= 12) monthFirstVotes++;
    }
  }
  final dayFirst = dayFirstVotes > monthFirstVotes;

  String? course;
  final swims = <HytekSwim>[];
  final skipped = <String>[];
  String? name;
  (String, String)? split;
  int? age;
  DateTime? birthDate;
  String? gender;
  var team = '';

  for (final line in lines) {
    if (course == null) {
      if (RegExp(r'Long Course Only', caseSensitive: false).hasMatch(line)) {
        course = 'lcm';
      } else if (RegExp(
        r'Short Course Only',
        caseSensitive: false,
      ).hasMatch(line)) {
        course = 'scm';
      }
    }
    final h = _ttSwimmerRe.firstMatch(line);
    if (h != null && !_ttSwimRe.hasMatch(line)) {
      name = h.group(1)!.trim();
      split = _splitFullName(name);
      age = int.tryParse(h.group(2)!);
      birthDate = _date(
        int.parse(h.group(3)!),
        int.parse(h.group(4)!),
        int.parse(h.group(5)!),
        dayFirst: dayFirst,
      );
      gender = switch ((h.group(6) ?? '').toUpperCase()) {
        'M' => 'male',
        'W' || 'F' => 'female',
        _ => null,
      };
      team = (h.group(7) ?? '').trim();
      if (team.isEmpty) team = 'No team';
      continue;
    }
    final m = _ttSwimRe.firstMatch(line);
    if (m == null || split == null) continue;
    final marker = (m.group(4) ?? '').toUpperCase();
    final letter = m.group(3)!.toUpperCase();
    final distance = int.parse(m.group(6)!);
    final stroke = switch (m.group(7)!.toLowerCase()) {
      'free' => 'free',
      'back' => 'back',
      'breast' => 'breast',
      'fly' => 'fly',
      _ => 'im',
    };
    final swimCourse = letter == 'L' ? 'lcm' : 'scm';
    final label = '$distance ${m.group(7)}';
    // Yards, splits taken from inside a longer race, and events the app
    // doesn't keep (25s, 75s, ...) are left out.
    if (letter == 'Y' || marker == 'S') {
      skipped.add(letter == 'Y' ? '$label (yards)' : '$label (split)');
      continue;
    }
    if (!isKeptEvent(stroke, distance, swimCourse)) {
      skipped.add('$label ${swimCourse == 'lcm' ? 'LCM' : 'SCM'}');
      continue;
    }
    final time = _readTime(m.group(2)!);
    final date = _date(
      int.parse(m.group(8)!),
      int.parse(m.group(9)!),
      int.parse(m.group(10)!),
      dayFirst: dayFirst,
    );
    if (time == null || time <= 0 || date == null) continue;
    final meet = m.group(11)!.trim().replaceAll(RegExp(r'\s+'), ' ');
    swims.add(
      HytekSwim(
        lastName: split.$1,
        firstName: split.$2,
        age: age,
        team: team,
        gender: gender,
        course: swimCourse,
        stroke: stroke,
        distance: distance,
        timeCs: time,
        eventTitle: label,
        birthDate: birthDate,
        meetName: meet.isEmpty ? 'Meet not named' : meet,
        date: date,
      ),
    );
  }

  DateTime? first;
  DateTime? last;
  for (final s in swims) {
    final d = s.date!;
    if (first == null || d.isBefore(first)) first = d;
    if (last == null || d.isAfter(last)) last = d;
  }
  return HytekMeet(
    meetName: switch (course) {
      'lcm' => 'Top times report (long course)',
      'scm' => 'Top times report (short course)',
      _ => 'Top times report',
    },
    startDate: first,
    endDate: last == first ? null : last,
    dateIsGuess: false,
    swims: swims,
    skippedEvents: skipped,
    isTopTimes: true,
  );
}

// ---- Relay Top Times reports (Team Manager) -----------------------------

// "Women 12&U 200 Medley Relay", "Men 11-14 200 Free Relay", "Mixed 200
// Free Relay".
final _rtEventRe = RegExp(
  r'^(Women|Men|Girls|Boys|Mixed|Female|Male)\b\s*(.*?)\s*(\d{2,4})\s+'
  r'(Free|Freestyle|Medley|IM|Back|Backstroke|Breast|Breaststroke|Fly|Butterfly)\s+Relay\s*$',
  caseSensitive: false,
);

// "1  2:34.73 L  F  A Relay  XSSC  7/25/2026  2026 3rd ALABANG ..."
final _rtSwimRe = RegExp(
  r'^(?:\*?\d+\s+)?[xX*]?((?:\d{1,2}:)?\d{1,2}\.\d{2})\s+([LSY])\b\s*'
  r'(?:([PFS])\s+)?([A-Z])\s+Relay\s+(.*?)\s*'
  r'(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\s*(.*)$',
);

// "Dior Barrido (11)", "Arvin Gian Sy, II (11)".
final _rtLegRe = RegExp(r'([^()]*?[A-Za-z][^()]*?)\s*\((\d{1,2})\)');

/// Reads a Team Manager "Relay Top Times" report: for each relay event
/// (gender, age group, distance, stroke) the club's best relays, each with
/// its own meet and date and, usually, its swimmers with their ages.
HytekMeet parseRelayTopTimes(String text) {
  final lines = [for (final l in text.split(RegExp(r'\r?\n'))) l.trim()]
    ..removeWhere((l) => l.isEmpty);

  // Day first or month first, as in [parseTopTimes].
  var dayFirstVotes = 0;
  var monthFirstVotes = 0;
  for (final l in lines) {
    for (final m in _ttDateRe.allMatches(l)) {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      if (a > 12 && b <= 12) dayFirstVotes++;
      if (b > 12 && a <= 12) monthFirstVotes++;
    }
  }
  final dayFirst = dayFirstVotes > monthFirstVotes;

  String? reportCourse;
  final relays = <HytekRelay>[];
  final skipped = <String>[];
  // The event being read, and the swimmers of the relay being read.
  String? title;
  String? gender;
  var ageGroup = '';
  var stroke = '';
  var distance = 0;
  final legs = <List<HytekLeg>>[];
  final pending = <HytekRelay>[];
  var reading = false; // the lines below belong to the last relay

  for (final line in lines) {
    if (reportCourse == null) {
      if (RegExp(r'Long Course Only', caseSensitive: false).hasMatch(line)) {
        reportCourse = 'lcm';
      } else if (RegExp(
        r'Short Course Only',
        caseSensitive: false,
      ).hasMatch(line)) {
        reportCourse = 'scm';
      }
    }
    final e = _rtEventRe.firstMatch(line);
    if (e != null) {
      title = line.replaceAll(RegExp(r'\s+'), ' ');
      gender = switch (e.group(1)!.toLowerCase()) {
        'women' || 'girls' || 'female' => 'female',
        'men' || 'boys' || 'male' => 'male',
        _ => 'mixed',
      };
      ageGroup = e.group(2)!.trim().replaceAll(RegExp(r'\s+'), ' ');
      distance = int.parse(e.group(3)!);
      // There are no back, breast or fly relays: those are medley relays.
      stroke = relayStroke(
        e.group(4)!.toLowerCase().startsWith('free') ? 'free' : 'medley',
      );
      reading = false;
      continue;
    }
    if (title == null) continue;
    final m = _rtSwimRe.firstMatch(line);
    if (m != null) {
      final letter = m.group(2)!;
      if (letter == 'Y') {
        skipped.add('$title (yards)');
        continue;
      }
      final time = _readTime(m.group(1)!);
      final date = _date(
        int.parse(m.group(6)!),
        int.parse(m.group(7)!),
        int.parse(m.group(8)!),
        dayFirst: dayFirst,
      );
      if (time == null || time <= 0 || date == null) continue;
      final meet = m.group(9)!.trim().replaceAll(RegExp(r'\s+'), ' ');
      final team = m.group(5)!.trim();
      final swimmers = <HytekLeg>[];
      legs.add(swimmers);
      reading = true;
      pending.add(
        HytekRelay(
          team: team.isEmpty ? 'No team' : team,
          letter: m.group(4)!,
          gender: gender!,
          ageGroup: ageGroup,
          course: letter == 'L' ? 'lcm' : 'scm',
          stroke: stroke,
          distance: distance,
          legDistance: 0, // set below, once the swimmers are counted
          timeCs: time,
          eventTitle: title,
          legs: swimmers,
          meetName: meet.isEmpty ? 'Meet not named' : meet,
          date: date,
        ),
      );
      continue;
    }
    // A result line this reader can't follow: its swimmers must not be
    // added to the relay above.
    if (RegExp(r'^(?:\*?\d+\s+)?[xX*]?(?:\d{1,2}:)?\d{1,2}\.\d{2}\b')
            .hasMatch(line) ||
        RegExp(
          r'^(?:\*?\d+\s+)?(?:DQ|NS|DNF|NT|SCR)\b',
          caseSensitive: false,
        ).hasMatch(line)) {
      skipped.add('$title (a line that could not be read)');
      reading = false;
      continue;
    }
    // The swimmers of the last relay, a few to a line.
    if (pending.isEmpty || !reading) continue;
    final swimmers = legs.last;
    for (final l in _rtLegRe.allMatches(line)) {
      final split = _splitFullName(l.group(1)!.trim());
      if (split == null) continue;
      swimmers.add(
        HytekLeg(
          swimmers.length + 1,
          split.$1,
          split.$2,
          int.parse(l.group(2)!),
        ),
      );
    }
  }

  for (var i = 0; i < pending.length; i++) {
    final r = pending[i];
    // Usually 4 swimmers; a few relays have more (6 x 50 = 300 Free).
    // A leg is 25, 50, 100 or 200 m: other counts are a misread, then
    // it is 4 legs and the swimmers aren't kept.
    final (count, leg) = relayLegs(
      r.distance,
      r.legs.length > 4 ? r.distance ~/ r.legs.length : r.distance ~/ 4,
    );
    final swimmers = r.legs.length <= count ? r.legs : const <HytekLeg>[];
    relays.add(
      HytekRelay(
        team: r.team,
        letter: r.letter,
        gender: r.gender,
        ageGroup: r.ageGroup,
        course: r.course,
        stroke: r.stroke,
        distance: r.distance,
        legDistance: leg,
        timeCs: r.timeCs,
        eventTitle: r.eventTitle,
        legs: swimmers,
        meetName: r.meetName,
        date: r.date,
      ),
    );
  }

  DateTime? first;
  DateTime? last;
  for (final r in relays) {
    final d = r.date!;
    if (first == null || d.isBefore(first)) first = d;
    if (last == null || d.isAfter(last)) last = d;
  }
  return HytekMeet(
    meetName: switch (reportCourse) {
      'lcm' => 'Relay top times report (long course)',
      'scm' => 'Relay top times report (short course)',
      _ => 'Relay top times report',
    },
    startDate: first,
    endDate: last == first ? null : last,
    dateIsGuess: false,
    swims: const [],
    relays: relays,
    skippedEvents: skipped,
    isTopTimes: true,
  );
}

// ---- Matching names to the club's swimmers ----------------------------

/// A club swimmer, as far as matching names goes.
class NamedSwimmer {
  const NamedSwimmer(this.id, this.firstName, this.lastName, [this.birthDate]);
  final String id;
  final String firstName;
  final String lastName;
  final DateTime? birthDate;
}

/// Finds the club swimmer a printed name belongs to, or null when there
/// is no single sure match. [aliases] are names coaches linked before
/// ("same as ..."), by name key.
String? matchSwimmer(
  HytekSwim swim,
  List<NamedSwimmer> swimmers,
  Map<String, String> aliases,
) => matchName(
  swim.firstName,
  swim.lastName,
  swimmers,
  aliases,
  birthDate: swim.birthDate,
);

/// [matchSwimmer] for a name in parts (also used for relay swimmers).
String? matchName(
  String firstName,
  String lastName,
  List<NamedSwimmer> swimmers,
  Map<String, String> aliases, {
  DateTime? birthDate,
}) {
  final key = nameKeyOf(firstName, lastName);
  final ids = {for (final s in swimmers) s.id};
  final alias = aliases[key];
  if (alias != null && ids.contains(alias)) return alias;

  String? only(Iterable<NamedSwimmer> found) {
    final list = found.toList();
    return list.length == 1 ? list.first.id : null;
  }

  final exact = only(
    swimmers.where((s) => nameKeyOf(s.firstName, s.lastName) == key),
  );
  if (exact != null) return exact;

  // Same last name and same first given name ("Maria" in the app,
  // "Maria Luisa C" in the results).
  final last = normalizeName(lastName);
  final firstWord = _firstWord(firstName);
  if (firstWord.isEmpty) return null;
  final byName = only(
    swimmers.where(
      (s) =>
          normalizeName(s.lastName) == last &&
          _firstWord(s.firstName) == firstWord,
    ),
  );
  if (byName != null || birthDate == null) return byName;

  // A Top Times report prints the birthday: the same birthday and the
  // same first name or surname is the same swimmer ("Christoff Ang" in
  // the app, "Christoff Von Edrich Ang" in the report).
  final lastWord = _lastWord(lastName);
  return only(
    swimmers.where(
      (s) =>
          s.birthDate != null &&
          _sameDay(s.birthDate!, birthDate) &&
          (_firstWord(s.firstName) == firstWord ||
              _lastWord(s.lastName) == lastWord),
    ),
  );
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _lastWord(String s) {
  final n = normalizeName(s);
  return n.substring(n.lastIndexOf(' ') + 1);
}

/// Swimmers who might be the same person as [swim], best first, for the
/// "Same as..." choice.
List<NamedSwimmer> likelySwimmers(
  String firstName,
  String lastName,
  List<NamedSwimmer> swimmers,
) {
  final last = normalizeName(lastName);
  final firstWord = _firstWord(firstName);
  int score(NamedSwimmer s) {
    var n = 0;
    if (normalizeName(s.lastName) == last) n += 2;
    if (_firstWord(s.firstName) == firstWord) n += 1;
    return n;
  }

  return swimmers.where((s) => score(s) > 0).toList()
    ..sort((a, b) => score(b).compareTo(score(a)));
}

String _firstWord(String s) {
  final n = normalizeName(s);
  final space = n.indexOf(' ');
  return space < 0 ? n : n.substring(0, space);
}

// ---- Seasonal Spreadsheet Reports (Team Manager) -------------------------

/// The PDF readers (web/pdf_text.js and lib/import/pdf_lines.dart) add
/// this line and then the positioned words of every page (as JSON, like
/// swimbasePickPdfWords) when the file is a Seasonal Spreadsheet Report:
/// its times sit in columns, so where each one is matters.
const seasonalWordsMarker = '@@SWIMHQ_PAGE_WORDS@@';

final _seasonDateRe = RegExp(
  r'^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*-(\d{1,2})-(\d{2,4})$',
  caseSensitive: false,
);
final _seasonTimeRe = RegExp(r'^(?:(\d{1,2}):)?(\d{1,2})\.(\d{2})$');
const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

class _Word {
  _Word(this.text, this.x, this.y, this.w);
  final String text;
  final double x;
  final double y;
  final double w;
  double get right => x + w;
  double get centre => x + w / 2;
}

/// Reads a Team Manager "Seasonal Spreadsheet Report": for each swimmer,
/// one line per meet (meet name, date) with the time swum in each event
/// column. The columns are printed again above every swimmer, as they
/// change with the swimmer's age (25s for the young ones). [pagesJson] is
/// a JSON list of pages, each a list of [text, x, y, width] (y counts up
/// from the bottom of the page).
HytekMeet parseSeasonalReport(String pagesJson) {
  final pages = <List<_Word>>[];
  try {
    for (final page in jsonDecode(pagesJson) as List) {
      pages.add([
        for (final w in page as List)
          if ((w as List)[0].toString().trim().isNotEmpty)
            _Word(
              w[0].toString().trim(),
              (w[1] as num).toDouble(),
              (w[2] as num).toDouble(),
              (w[3] as num).toDouble(),
            ),
      ]);
    }
  } catch (_) {
    return HytekMeet(
      meetName: null,
      startDate: null,
      dateIsGuess: false,
      swims: const [],
      skippedEvents: const [],
    );
  }

  String? course;
  var team = '';
  final swims = <HytekSwim>[];
  final skipped = <String>[];
  (String, String)? name; // (last, first)
  // The event columns for the swimmer being read: where each sits.
  var columns = <({double x, int distance, String stroke, String label})>[];
  var distances = <_Word>[];

  for (final page in pages) {
    // Lines, top of the page first.
    final sorted = [...page]
      ..sort((a, b) {
        final dy = b.y - a.y;
        return dy.abs() > 0.01 ? dy.sign.toInt() : a.x.compareTo(b.x);
      });
    final rows = <List<_Word>>[];
    for (final w in sorted) {
      if (rows.isNotEmpty && (rows.last.first.y - w.y).abs() <= 2) {
        rows.last.add(w);
      } else {
        rows.add([w]);
      }
    }
    for (final row in rows) {
      row.sort((a, b) => a.x.compareTo(b.x));
      final line = row.map((w) => w.text).join(' ');
      if (course == null) {
        if (RegExp(r'Long Course Only', caseSensitive: false).hasMatch(line)) {
          course = 'lcm';
        } else if (RegExp(
          r'Short Course Only',
          caseSensitive: false,
        ).hasMatch(line)) {
          course = 'scm';
        } else if (RegExp(
          r'Yards? Only',
          caseSensitive: false,
        ).hasMatch(line)) {
          course = 'yards';
        }
      }
      final licensed = RegExp(
        r'Licensed To:\s*(.+?)(?:\s+HY-TEK.*)?$',
        caseSensitive: false,
      ).firstMatch(line);
      if (licensed != null) {
        if (team.isEmpty) team = licensed.group(1)!.trim();
        continue;
      }
      if (RegExp(
        r'HY-TEK|Seasonal Spreadsheet|Times since|Course Only|Yards? Only',
        caseSensitive: false,
      ).hasMatch(line)) {
        continue;
      }

      // The distances line ("50 100 200 ... 400").
      if (row.length >= 3 &&
          row.every((w) => RegExp(r'^\d{2,4}$').hasMatch(w.text))) {
        distances = row;
        continue;
      }
      // The strokes line ("Free Free ... IM"): each stroke goes with the
      // distance printed just above it.
      if (row.length >= 3 &&
          row.every(
            (w) => RegExp(
              r'^(Free|Back|Breast|Fly|IM)$',
              caseSensitive: false,
            ).hasMatch(w.text),
          )) {
        columns = [];
        for (final w in row) {
          _Word? best;
          for (final d in distances) {
            if (best == null ||
                (d.centre - w.centre).abs() < (best.centre - w.centre).abs()) {
              best = d;
            }
          }
          if (best == null || (best.centre - w.centre).abs() > 15) continue;
          final stroke = switch (w.text.toLowerCase()) {
            'free' => 'free',
            'back' => 'back',
            'breast' => 'breast',
            'fly' => 'fly',
            _ => 'im',
          };
          final distance = int.parse(best.text);
          columns.add((
            x: w.centre,
            distance: distance,
            stroke: stroke,
            label: '$distance ${w.text}',
          ));
        }
        continue;
      }

      final dateAt = row.indexWhere((w) => _seasonDateRe.hasMatch(w.text));
      if (dateAt < 0) {
        // A swimmer's name ("Dela Cruz, Maria Luisa").
        if (line.contains(',') &&
            !row.any((w) => _seasonTimeRe.hasMatch(w.text))) {
          final i = line.indexOf(',');
          final last = _tidy(line.substring(0, i).trim());
          final first = _tidy(line.substring(i + 1).trim());
          if (last.isNotEmpty && first.isNotEmpty) name = (last, first);
        }
        continue;
      }
      if (name == null) continue;

      // A meet line: meet name, date, then the times in their columns.
      final dm = _seasonDateRe.firstMatch(row[dateAt].text)!;
      final month =
          _months.indexOf(dm.group(1)!.substring(0, 3).toLowerCase()) + 1;
      var year = int.parse(dm.group(3)!);
      if (year < 100) year += 2000;
      final day = int.parse(dm.group(2)!);
      final date = DateTime(year, month, day);
      if (date.month != month) continue;
      final dateWord = row[dateAt];
      final meet = [
        for (final w in row)
          if (w.x < dateWord.x - 1) w.text,
      ].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      for (final w in row) {
        if (w.x <= dateWord.right) continue;
        final t = _seasonTimeRe.firstMatch(w.text);
        if (t == null) continue;
        // Times are printed a little to the right of their column title.
        final at = w.centre - 8;
        ({double x, int distance, String stroke, String label})? col;
        for (final c in columns) {
          if (col == null || (c.x - at).abs() < (col.x - at).abs()) col = c;
        }
        if (col == null || (col.x - at).abs() > 18) continue;
        final minutes = int.parse(t.group(1) ?? '0');
        final seconds = int.parse(t.group(2)!);
        if (minutes > 0 && seconds >= 60) continue;
        final timeCs = minutes * 6000 + seconds * 100 + int.parse(t.group(3)!);
        if (course == 'yards') {
          skipped.add('${col.label} (yards)');
          continue;
        }
        final swimCourse = course ?? 'scm';
        if (!isKeptEvent(col.stroke, col.distance, swimCourse)) {
          skipped.add('${col.label} ${swimCourse == 'lcm' ? 'LCM' : 'SCM'}');
          continue;
        }
        swims.add(
          HytekSwim(
            lastName: name.$1,
            firstName: name.$2,
            age: null,
            team: team.isEmpty ? 'No team' : team,
            gender: null,
            course: course,
            stroke: col.stroke,
            distance: col.distance,
            timeCs: timeCs,
            eventTitle: '${col.label} · ${meet.isEmpty ? 'Meet' : meet}',
            meetName: meet.isEmpty ? 'Meet not named' : meet,
            date: date,
          ),
        );
      }
    }
  }

  DateTime? first;
  DateTime? last;
  for (final s in swims) {
    final d = s.date!;
    if (first == null || d.isBefore(first)) first = d;
    if (last == null || d.isAfter(last)) last = d;
  }
  return HytekMeet(
    meetName: switch (course) {
      'lcm' => 'Seasonal report (long course)',
      'scm' => 'Seasonal report (short course)',
      _ => 'Seasonal report',
    },
    startDate: first,
    endDate: last == first ? null : last,
    dateIsGuess: false,
    swims: swims,
    skippedEvents: skipped,
    isTopTimes: true,
    isSeasonal: true,
  );
}
