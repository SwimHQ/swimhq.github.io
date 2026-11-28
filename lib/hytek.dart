/// Reads the text of a Hy-Tek Meet Manager results PDF and picks out
/// every swim: who swam (name, age, team), the event, and the final time,
/// and for relays the team, time and the swimmers in order. Diving and
/// yard events are left out, as are swims with no time (DQ, NS, DNF,
/// scratches).
///
/// The text comes from web/pdf_text.js, one printed line per line (with
/// side-by-side columns already put one after the other).
library;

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
  final int timeCs;

  /// The event line as printed, e.g. "Event 12 Girls 11-12 100 LC Meter
  /// Butterfly", for showing the coach.
  final String eventTitle;

  /// "Maria Luisa Dela Cruz".
  String get displayName => '$firstName $lastName'.trim();

  /// The name the way it is matched and remembered ("maria luisa dela cruz").
  String get nameKey => nameKeyOf(firstName, lastName);
}

/// One swimmer on a relay team, as printed ("Reyes, Paolo 15").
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
  });

  final String team;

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

  /// "200 Medley Relay".
  String get label =>
      '$distance ${switch (stroke) {
        'free' => 'Free',
        'medley' => 'Medley',
        'back' => 'Back',
        'breast' => 'Breast',
        'fly' => 'Fly',
        _ => stroke,
      }} Relay';
}

/// Everything read from one results PDF.
class HytekMeet {
  HytekMeet({
    required this.meetName,
    required this.startDate,
    this.endDate,
    required this.dateIsGuess,
    required this.swims,
    this.relays = const [],
    required this.skippedEvents,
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
  final List<HytekRelay> relays;

  /// Event titles that were left out (yards, diving, ...).
  final List<String> skippedEvents;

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
final _timeRe = RegExp(r'^[xXJj*]?((\d{1,2}):)?(\d{1,2})\.(\d{2})([LSYlsy]?)$');
final _statusRe = RegExp(
  r'^(DQ|DSQ|NS|DNS|DNF|SCR|DFS|DNC|NP|NT|X?DQ)$',
  caseSensitive: false,
);
final _placeRe = RegExp(r'^(\*?\d{1,3}|-{1,3})$');
final _ageRe = RegExp(r'^\d{1,2}$');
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
    return _Event(title, gender, course, stroke, int.parse(d.group(1)!));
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
HytekSwim? _readRow(String line, _Event event) {
  final tokens = line.trim().split(RegExp(r'\s+'));
  var i = 0;
  if (tokens.isNotEmpty && _placeRe.hasMatch(tokens[0])) i = 1;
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
  // No time swum: disqualified, no-show, scratched, ...
  if (rest.any((t) => _statusRe.hasMatch(t) && t.toUpperCase() != 'NT')) {
    return null;
  }
  // The last time on the line is the time swum (the ones before it are
  // the entry/seed and prelim times).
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

  final split = _splitName(name);
  if (split == null) return null;
  return HytekSwim(
    lastName: split.$1,
    firstName: split.$2,
    age: age,
    team: team,
    gender: event.gender,
    course: event.course ?? timeCourse,
    stroke: event.stroke,
    distance: event.distance,
    timeCs: time,
    eventTitle: event.title,
  );
}

/// "Dela Cruz, Maria" -> ("Dela Cruz", "Maria"), tidied.
(String, String)? _splitName(String name) {
  String last, first;
  if (name.contains(',')) {
    // "Uy, II, Mateo Luis": the II (Jr, III, ...) belongs to the last name.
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

/// The relay swimmers on a line under a relay ("Reyes, Paolo 15
/// Bautista, Diego 17", or "1) Reyes, Paolo 15 2) ...").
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
  final lines = text.split(RegExp(r'\r?\n'));
  String? meetName;
  DateTime? date;
  DateTime? endDate;
  var dateIsGuess = false;
  final swims = <HytekSwim>[];
  final relays = <HytekRelay>[];
  HytekRelay? relay; // the relay whose swimmers may follow
  final skipped = <String>[];
  _Event? event;
  var inEvent = false;
  String? pendingName; // a name that wrapped onto the next line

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
      event = _readEvent(e.group(1)!, e.group(2)!, skipped.add);
      // "(Event 12 ...)" at the top of a page repeats an event already
      // seen: don't list it twice.
      if (skipped.length > before && skipped.indexOf(skipped.last) < before) {
        skipped.removeLast();
      }
      inEvent = true;
      pendingName = null;
      relay = null;
      continue;
    }
    if (!inEvent || event == null) continue;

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
      // "2 Bautista, Diego Rafael" then "17 XSSJ 1:03.78".
      if (RegExp(r'^\d{1,2}\s').hasMatch(line)) row = '$pendingName $line';
      pendingName = null;
    }
    final swim = _readRow(row, event);
    if (swim != null) {
      swims.add(swim);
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
    relays: relays,
    skippedEvents: skipped,
  );
}

// ---- Matching names to the club's swimmers ----------------------------

/// A club swimmer, as far as matching names goes.
class NamedSwimmer {
  const NamedSwimmer(this.id, this.firstName, this.lastName);
  final String id;
  final String firstName;
  final String lastName;
}

/// Finds the club swimmer a printed name belongs to, or null when there
/// is no single sure match. [aliases] are names coaches linked before
/// ("same as ..."), by name key.
String? matchSwimmer(
  HytekSwim swim,
  List<NamedSwimmer> swimmers,
  Map<String, String> aliases,
) => matchName(swim.firstName, swim.lastName, swimmers, aliases);

/// [matchSwimmer] for a name in parts (also used for relay swimmers).
String? matchName(
  String firstName,
  String lastName,
  List<NamedSwimmer> swimmers,
  Map<String, String> aliases,
) {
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
  return only(
    swimmers.where(
      (s) =>
          normalizeName(s.lastName) == last &&
          _firstWord(s.firstName) == firstWord,
    ),
  );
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
