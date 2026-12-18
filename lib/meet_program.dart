/// Reads a Hy-Tek "Meet Program" PDF (the heat sheet: every event, heat
/// and lane with each swimmer's seed time) and picks out one club's
/// swims, for the coach's "Swimmer events from meet program" tool.
///
/// The PDF comes in as positioned words (see swimbasePickPdfWords in
/// web/pdf_text.js): programs print two columns side by side and a
/// column can start in the middle of an event, so the words are sorted
/// into columns by where the "Heat" and "Event" titles start.
///
/// Pure Dart so it can be tested without a browser.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'hytek.dart'
    show NamedSwimmer, isOurTeam, matchName, normalizeName, normalizeTeam;

// ---- What a program holds ----------------------------------------------

/// One swimmer (or relay team) in one lane of one heat.
class ProgramEntry {
  ProgramEntry({
    required this.order,
    required this.eventNumber,
    required this.eventTitle,
    required this.heat,
    required this.heatCount,
    required this.lane,
    required this.name,
    required this.age,
    required this.team,
    required this.seed,
    this.relayLetter,
    this.legs = const [],
    this.printedStart,
  });

  /// Place in the program (0 = first lane of the first heat).
  final int order;
  final String eventNumber;

  /// "Boys 8-9 50 LC Meter Freestyle".
  final String eventTitle;
  final int heat;

  /// Heats in the event, when printed ("Heat 2 of 14").
  int? heatCount;
  final int lane;

  /// "Carpio, Kieran Christopher" as printed (a relay: the team).
  final String name;
  final int? age;
  final String team;

  /// "41.73", "1:01.36" or "NT".
  final String seed;

  /// "A" for a relay team, else null.
  final String? relayLetter;

  /// Relay swimmers, in order: (printed name, age).
  final List<(String, int?)> legs;

  /// Heat start time printed in the program, minutes after midnight.
  final int? printedStart;

  bool get isRelay => relayLetter != null;

  /// "Kieran Christopher Carpio".
  String get displayName =>
      isRelay ? '$team $relayLetter'.trim() : firstLastOf(name);

  ({String first, String last}) get nameParts => splitPrinted(name);

  /// "Boys 8-9".
  String get ageGroup => describeEvent(eventTitle).ageGroup;

  /// "50 Free", "200 Med Relay".
  String get race => describeEvent(eventTitle).race;

  /// Race distance in metres (or yards), 0 when not printed.
  int get distance => describeEvent(eventTitle).distance;

  double? get seedSeconds => parseSeconds(seed);
}

/// One meet program PDF (usually one session, like "Day 3 AM").
class MeetProgram {
  MeetProgram({
    required this.fileName,
    required this.meetName,
    required this.session,
    required this.entries,
  });

  final String fileName;

  /// "2026 BATANG PINOY SWIMMING CHAMPIONSHIP".
  final String meetName;

  /// "DAY 3 AM", or the file name when the program doesn't say.
  final String session;
  final List<ProgramEntry> entries;

  /// Heats in the order they swim: (event number, heat).
  List<(String, int)> get heats {
    final seen = <(String, int)>{};
    return [
      for (final e in entries)
        if (seen.add((e.eventNumber, e.heat))) (e.eventNumber, e.heat),
    ];
  }

  /// Teams in the program with how many lanes each has, most first.
  List<MapEntry<String, int>> get teams {
    final counts = <String, int>{};
    for (final e in entries) {
      if (e.team.isEmpty) continue;
      counts[e.team] = (counts[e.team] ?? 0) + 1;
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

// ---- Small helpers ------------------------------------------------------

final _timeRe = RegExp(r'^(?:(\d{1,2}):)?(\d{1,2})\.(\d{2})[A-Za-z]?$');
final _seedWordRe = RegExp(r'^(NT|NS|NP|SCR|DQ)$', caseSensitive: false);

/// "1:01.36" -> 61.36, "41.73" -> 41.73, "NT" -> null.
double? parseSeconds(String s) {
  final m = _timeRe.firstMatch(s.trim());
  if (m == null) return null;
  final min = int.tryParse(m.group(1) ?? '0') ?? 0;
  return min * 60 + int.parse(m.group(2)!) + int.parse(m.group(3)!) / 100;
}

/// pdf.js reads "ñ" in these programs as "nñ" ("Ibanñez"); put it back.
String fixLetters(String s) =>
    s.replaceAll('nñ', 'ñ').replaceAll('Nñ', 'Ñ').replaceAll('NÑ', 'Ñ');

/// "Carpio, Kieran Christopher" -> first "Kieran Christopher", last
/// "Carpio". A name with no comma is read as "First ... Last".
({String first, String last}) splitPrinted(String printed) {
  final s = printed.replaceAll(RegExp(r',\s*,'), ',').trim();
  final comma = s.indexOf(',');
  if (comma >= 0) {
    return (
      first: s.substring(comma + 1).trim(),
      last: s.substring(0, comma).trim(),
    );
  }
  final words = s.split(RegExp(r'\s+'));
  if (words.length < 2) return (first: s, last: '');
  return (
    first: words.sublist(0, words.length - 1).join(' '),
    last: words.last,
  );
}

/// "Carpio, Kieran Christopher" -> "Kieran Christopher Carpio", with the
/// capitals of the program tidied ("DE Guzman" -> "De Guzman").
String firstLastOf(String printed) {
  final p = splitPrinted(printed);
  return [p.first, _tidyCaps(p.last)].where((s) => s.isNotEmpty).join(' ');
}

String _tidyCaps(String s) => s.replaceAllMapped(
  RegExp(r'\b([A-ZÑ]{2,})\b'),
  (m) => RegExp(r'^(II|III|IV|VI|VII|JR|SR)$').hasMatch(m[1]!)
      ? m[1]!
      : m[1]![0] + m[1]!.substring(1).toLowerCase(),
);

const _strokes = {
  'freestyle': 'Free',
  'free': 'Free',
  'backstroke': 'Back',
  'back': 'Back',
  'breaststroke': 'Breast',
  'breast': 'Breast',
  'butterfly': 'Fly',
  'fly': 'Fly',
  'individual medley': 'IM',
  'im': 'IM',
  'medley relay': 'Med Relay',
  'freestyle relay': 'Free Relay',
  'free relay': 'Free Relay',
};

/// "Boys 8-9 50 LC Meter Freestyle" -> age group "Boys 8-9", race
/// "50 Free", distance 50.
({String ageGroup, String race, int distance}) describeEvent(String title) {
  final t = title.trim();
  final m = RegExp(
    r'^(.*?)\s*\b(\d{2,4})\s+(?:(?:LC|SC)\s+)?(?:Meter|Metre|Yard|M|Y)s?\b\s*(.*)$',
    caseSensitive: false,
  ).firstMatch(t);
  if (m == null) return (ageGroup: t, race: '', distance: 0);
  final distance = int.parse(m[2]!);
  final strokeText = m[3]!.trim().toLowerCase();
  var stroke = m[3]!.trim();
  for (final e in _strokes.entries) {
    if (strokeText == e.key) stroke = e.value;
  }
  return (
    ageGroup: m[1]!.trim(),
    race: '$distance $stroke'.trim(),
    distance: distance,
  );
}

/// "7:44 AM" -> minutes after midnight.
int? parseClock(String s) {
  final m = RegExp(r'^\s*(\d{1,2})(?::(\d{2}))?\s*([AaPp])\.?\s*[Mm]?\.?\s*$')
      .firstMatch(s);
  if (m == null) {
    final h24 = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*$').firstMatch(s);
    if (h24 == null) return null;
    final h = int.parse(h24[1]!), min = int.parse(h24[2]!);
    if (h > 23 || min > 59) return null;
    return h * 60 + min;
  }
  var h = int.parse(m[1]!);
  final min = int.parse(m[2] ?? '0');
  if (h < 1 || h > 12 || min > 59) return null;
  final pm = m[3]!.toLowerCase() == 'p';
  if (h == 12) h = 0;
  return (pm ? h + 12 : h) * 60 + min;
}

/// Minutes after midnight -> "7:44 AM".
String clockText(int minutes) {
  final m = minutes % (24 * 60);
  final h = m ~/ 60, min = m % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${min.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

// ---- Reading the PDF words ---------------------------------------------

class _Word {
  _Word(this.text, this.x, this.y, this.w);
  final String text;
  final double x, y, w;
}

final _eventRe = RegExp(r'^Event\s+(\d+[A-Z]?)\s*(.*)$', caseSensitive: false);
final _heatRe = RegExp(
  r'^Heat\s+(\d+)(?:\s+of\s+(\d+))?\b(.*)$',
  caseSensitive: false,
);
final _continuedRe = RegExp(r'\(#\s*(\d+[A-Z]?)\s+([^)]*)\)');
final _clockRe = RegExp(r'\b(\d{1,2}:\d{2}\s*[AaPp]\.?[Mm]\.?)');
final _legRe = RegExp(r'(\d)\)\s*([^()]*?)\s*(?:\b(\d{1,2})\b)?\s*(?=\d\)|$)');

/// Reads a meet program from [pagesJson]: a JSON list of pages, each a
/// list of [text, x, y, width] with y counting up from the bottom.
MeetProgram parseMeetProgram(String pagesJson, {String fileName = ''}) {
  final pages = [
    for (final page in jsonDecode(pagesJson) as List)
      [
        for (final w in page as List)
          if (((w as List)[0] as String).trim().isNotEmpty)
            _Word(
              fixLetters((w[0] as String).trim()),
              (w[1] as num).toDouble(),
              (w[2] as num).toDouble(),
              (w[3] as num).toDouble(),
            ),
      ],
  ];

  var meetName = '';
  var session = '';
  final entries = <ProgramEntry>[];
  String? eventNumber;
  var eventTitle = '';
  var heat = 0;
  int? heatCount;
  int? heatStart;
  ProgramEntry? last;

  void setEvent(String number, String title) {
    if (number != eventNumber) {
      heat = 0;
      heatCount = null;
      heatStart = null;
    }
    eventNumber = number;
    if (title.trim().isNotEmpty) eventTitle = title.trim();
  }

  for (final words in pages) {
    // The page heading: the HY-TEK line, meet name and "Meet Program -".
    var headBottom = double.infinity;
    for (final w in words) {
      if (w.text.contains('HY-TEK')) headBottom = math.min(headBottom, w.y);
    }
    for (final w in words) {
      final t = w.text;
      if (w.y > headBottom - 40 &&
          RegExp(r'^Meet Program\b', caseSensitive: false).hasMatch(t)) {
        session = t
            .replaceFirst(
              RegExp(r'^Meet Program\s*-?\s*', caseSensitive: false),
              '',
            )
            .trim();
        headBottom = math.min(headBottom, w.y);
      }
      final dated = RegExp(r'^(.*?)\s+-\s+.*\d{1,2}/\d{1,2}/\d{2,4}')
          .firstMatch(t);
      if (dated != null && !t.contains('HY-TEK') && w.y > headBottom - 30) {
        meetName = dated[1]!.trim();
        headBottom = math.min(headBottom, w.y);
      }
    }
    if (session.isNotEmpty && meetName.isNotEmpty) {
      // "Meet Program - 2026 BATANG PINOY ... DAY 3 AM" -> "DAY 3 AM".
      final idx = session.toUpperCase().indexOf(meetName.toUpperCase());
      if (idx >= 0) {
        final rest = session.substring(idx + meetName.length).trim();
        if (rest.isNotEmpty) session = rest;
      }
    }
    final body = [
      for (final w in words)
        if (headBottom == double.infinity || w.y < headBottom - 1) w,
    ];

    // Columns start where the "Heat", "Event" and "Lane" titles start.
    final xs = [
      for (final w in body)
        if (RegExp(r'^(Heat|Event|Lane)\b').hasMatch(w.text)) w.x,
    ]..sort();
    final starts = <double>[];
    for (final x in xs) {
      if (starts.isEmpty || x - starts.last > 100) starts.add(x);
    }
    if (starts.isEmpty) starts.add(0);
    final columns = [for (final _ in starts) <_Word>[]];
    for (final w in body) {
      var col = 0;
      for (var i = 0; i < starts.length; i++) {
        if (w.x >= starts[i] - 6) col = i;
      }
      columns[col].add(w);
    }

    for (final colWords in columns) {
      for (final row in _rows(colWords)) {
        final text = row.map((w) => w.text).join(' ');
        final ev = _eventRe.firstMatch(text);
        if (ev != null) {
          setEvent(ev[1]!, ev[2]!);
          last = null;
          continue;
        }
        final ht = _heatRe.firstMatch(text);
        if (ht != null) {
          final cont = _continuedRe.firstMatch(text);
          if (cont != null) setEvent(cont[1]!, cont[2]!);
          heat = int.parse(ht[1]!);
          if (ht[2] != null) heatCount = int.parse(ht[2]!);
          final clock = _clockRe.firstMatch(ht[3]!);
          heatStart = clock == null ? null : parseClock(clock[1]!);
          last = null;
          continue;
        }
        if (RegExp(r'^Lane\b').hasMatch(text)) continue;
        if (eventNumber == null || heat == 0) continue;

        final isRelay = RegExp(
          r'relay',
          caseSensitive: false,
        ).hasMatch(eventTitle);
        // Relay swimmers under a relay team: "1) Last, First 11 2) ...".
        if (isRelay && RegExp(r'^\d\)').hasMatch(text) && last != null) {
          for (final m in _legRe.allMatches(text)) {
            final name = m[2]!.trim();
            if (name.isEmpty) continue;
            last.legs.add((name, int.tryParse(m[3] ?? '')));
          }
          continue;
        }

        final laneMatch = RegExp(r'^(\d{1,2})(?:\s+(.*))?$')
            .firstMatch(row.first.text);
        if (laneMatch == null) {
          // A long name that wrapped: the age, team and seed sit on the
          // next line ("Dabac, Natsumi Agatha Marie D" / "9 Muntinlupa").
          if (last != null && !last.isRelay) {
            final fill = _readRest(row.map((w) => w.text).toList());
            if (last.seed.isEmpty && fill.seed.isNotEmpty) {
              final fixed = ProgramEntry(
                order: last.order,
                eventNumber: last.eventNumber,
                eventTitle: last.eventTitle,
                heat: last.heat,
                heatCount: last.heatCount,
                lane: last.lane,
                name: last.name,
                age: last.age ?? fill.age,
                team: last.team.isNotEmpty ? last.team : fill.team,
                seed: fill.seed,
                printedStart: last.printedStart,
              );
              entries[entries.length - 1] = fixed;
              last = fixed;
            }
          }
          continue;
        }
        final lane = int.parse(laneMatch[1]!);
        final rest = [
          if (laneMatch[2] != null) laneMatch[2]!,
          for (final w in row.skip(1)) w.text,
        ];
        if (rest.isEmpty) continue;

        ProgramEntry entry;
        if (isRelay) {
          final r = _readRelay(rest);
          entry = ProgramEntry(
            order: entries.length,
            eventNumber: eventNumber!,
            eventTitle: eventTitle,
            heat: heat,
            heatCount: heatCount,
            lane: lane,
            name: r.team,
            age: null,
            team: r.team,
            seed: r.seed,
            relayLetter: r.letter,
            legs: [],
            printedStart: heatStart,
          );
        } else {
          // The name is the first piece; an age can be stuck on its end
          // ("Joson, Alonzo Miguel Syquio N8").
          var name = rest.first;
          int? stuckAge;
          final glued = RegExp(r'^(.*?[A-Za-z.])(\d{1,2})[A-Z]?$')
              .firstMatch(name);
          if (glued != null && glued[1]!.contains(',')) {
            name = glued[1]!;
            stuckAge = int.parse(glued[2]!);
          }
          final r = _readRest(rest.sublist(1));
          entry = ProgramEntry(
            order: entries.length,
            eventNumber: eventNumber!,
            eventTitle: eventTitle,
            heat: heat,
            heatCount: heatCount,
            lane: lane,
            name: name.trim(),
            age: r.age ?? stuckAge,
            team: r.team,
            seed: r.seed,
            printedStart: heatStart,
          );
        }
        entries.add(entry);
        last = entry;
      }
    }
  }

  // The heat count can be printed only on later heats.
  final counts = <String, int>{};
  for (final e in entries) {
    final c = e.heatCount ?? e.heat;
    counts[e.eventNumber] = math.max(counts[e.eventNumber] ?? 0, c);
  }
  for (final e in entries) {
    e.heatCount = counts[e.eventNumber];
  }

  return MeetProgram(
    fileName: fileName,
    meetName: meetName,
    session: session.isNotEmpty
        ? session
        : fileName.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), ''),
    entries: entries,
  );
}

/// Words of one column grouped into lines, top to bottom. The team and
/// seed can sit a point higher than the name, so lines are a little
/// forgiving.
List<List<_Word>> _rows(List<_Word> words) {
  final sorted = [...words]..sort((a, b) => b.y.compareTo(a.y));
  final rows = <List<_Word>>[];
  double? rowY;
  for (final w in sorted) {
    if (rowY != null && (rowY - w.y).abs() <= 3) {
      rows.last.add(w);
    } else {
      rows.add([w]);
      rowY = w.y;
    }
  }
  for (final r in rows) {
    r.sort((a, b) => a.x.compareTo(b.x));
  }
  return rows;
}

/// After the name: age, team, seed time and the "_____" for writing the
/// final time.
({int? age, String team, String seed}) _readRest(List<String> parts) {
  int? age;
  var seed = '';
  final team = <String>[];
  for (var p in parts) {
    p = p.replaceAll(RegExp(r'_{2,}'), '').trim();
    if (p.isEmpty) continue;
    if (age == null && team.isEmpty && RegExp(r'^\d{1,2}$').hasMatch(p)) {
      age = int.parse(p);
    } else if (_timeRe.hasMatch(p) || _seedWordRe.hasMatch(p)) {
      seed = p;
    } else {
      // "9 Tacurong City" when the age and team came as one piece.
      final m = RegExp(r'^(\d{1,2})\s+(.+)$').firstMatch(p);
      if (age == null && team.isEmpty && m != null) {
        age = int.parse(m[1]!);
        p = m[2]!;
      }
      // "Davao City 41.57" as one piece.
      final t = RegExp(r'^(.*?)\s+(\S+)$').firstMatch(p);
      if (t != null &&
          (_timeRe.hasMatch(t[2]!) || _seedWordRe.hasMatch(t[2]!))) {
        team.add(t[1]!);
        seed = t[2]!;
      } else {
        team.add(p);
      }
    }
  }
  return (age: age, team: team.join(' ').trim(), seed: seed);
}

/// A relay lane: team, relay letter ("A") and seed.
({String team, String letter, String seed}) _readRelay(List<String> parts) {
  var seed = '';
  var letter = 'A';
  final team = <String>[];
  for (var p in parts) {
    p = p.replaceAll(RegExp(r'_{2,}'), '').trim();
    if (p.isEmpty) continue;
    if (_timeRe.hasMatch(p) || _seedWordRe.hasMatch(p)) {
      seed = p;
    } else if (RegExp(r'^[A-Z]$').hasMatch(p) && team.isNotEmpty) {
      letter = p;
    } else {
      final m = RegExp(r'^(.*?)\s+([A-Z])$').firstMatch(p);
      if (m != null && team.isEmpty) {
        team.add(m[1]!);
        letter = m[2]!;
      } else {
        team.add(p);
      }
    }
  }
  return (team: team.join(' ').trim(), letter: letter, seed: seed);
}

// ---- Picking the club's swims -------------------------------------------

/// What the coach asked to look for.
class ProgramSearch {
  const ProgramSearch({
    this.teamNames = const [],
    this.roster = const [],
    this.matchRoster = true,
    this.otherNames = const [],
    this.meetDate,
  });

  /// Team abbreviations / short names as printed ("XSSJ", "San Juan City").
  final List<String> teamNames;

  /// The club's swimmers, to find them under another team's name.
  final List<NamedSwimmer> roster;
  final bool matchRoster;

  /// Swimmers from other teams to add, one name each ("First Last" or
  /// "Last, First").
  final List<String> otherNames;

  /// For checking roster ages; today when null.
  final DateTime? meetDate;
}

/// One of the club's swims, ready for the summary.
class ProgramSwim {
  ProgramSwim({
    required this.program,
    required this.entry,
    required this.swimmer,
    required this.age,
    required this.otherTeam,
  });

  final MeetProgram program;
  final ProgramEntry entry;

  /// "Kieran Christopher Carpio" (a relay: one of our relay swimmers).
  final String swimmer;
  final int? age;

  /// True when the swim is listed under another team in the program.
  final bool otherTeam;

  /// Estimated race start, minutes after midnight (see [estimateTimes]).
  int? raceTime;

  /// When to go to the ready bench, minutes after midnight.
  int? benchTime;

  /// "Event 501, Heat 11" or "Start of session".
  String benchCall = '';
}

/// The club's swims in [program], in program order.
List<ProgramSwim> findSwims(MeetProgram program, ProgramSearch search) {
  final today = search.meetDate ?? DateTime.now();
  final others = [
    for (final n in search.otherNames)
      if (n.trim().isNotEmpty) splitPrinted(n.trim()),
  ];

  bool ageFits(NamedSwimmer s, int? age) => _ageFits(s, age, today);

  /// Our swimmer or a named swimmer from another team?
  bool isWanted(String printed, int? age, {required bool ours}) {
    final p = splitPrinted(printed);
    if (search.matchRoster && search.roster.isNotEmpty && !ours) {
      final id = matchName(p.first, p.last, search.roster, const {});
      if (id != null) {
        final s = search.roster.firstWhere((s) => s.id == id);
        if (ageFits(s, age)) return true;
      }
    }
    for (final o in others) {
      if (_sameName(o.first, o.last, p.first, p.last)) return true;
    }
    return false;
  }

  final swims = <ProgramSwim>[];
  for (final e in program.entries) {
    final ours =
        isOurTeam(e.team, search.teamNames) ||
        search.teamNames.any(
          (t) =>
              normalizeTeam(t).isNotEmpty &&
              normalizeTeam(e.team) == normalizeTeam(t),
        );
    if (e.isRelay) {
      final legs = [
        for (final l in e.legs)
          if (ours || isWanted(l.$1, l.$2, ours: false)) l,
      ];
      if (ours && legs.isEmpty) {
        swims.add(
          ProgramSwim(
            program: program,
            entry: e,
            swimmer: e.displayName,
            age: null,
            otherTeam: false,
          ),
        );
      }
      for (final l in legs) {
        swims.add(
          ProgramSwim(
            program: program,
            entry: e,
            swimmer: firstLastOf(l.$1),
            age: l.$2,
            otherTeam: !ours,
          ),
        );
      }
      continue;
    }
    if (ours || isWanted(e.name, e.age, ours: false)) {
      swims.add(
        ProgramSwim(
          program: program,
          entry: e,
          swimmer: firstLastOf(e.name),
          age: e.age,
          otherTeam: !ours,
        ),
      );
    }
  }
  return swims;
}

/// Same person: same last name and same first given name, or all the
/// words the coach typed are in the printed name (programs cut long
/// names short, so a printed word may be only the start of a typed one).
bool _sameName(String first, String last, String pFirst, String pLast) {
  final a = normalizeName('$first $last').split(' ');
  final b = normalizeName('$pFirst $pLast').split(' ');
  if (a.isEmpty || b.isEmpty || a.first.isEmpty) return false;
  final l1 = normalizeName(last), l2 = normalizeName(pLast);
  final f1 = normalizeName(first).split(' ').first;
  final f2 = normalizeName(pFirst).split(' ').first;
  if (l1.isNotEmpty && l1 == l2 && f1 == f2) return true;
  // "Gabriel Tapuro" typed, "Tapuro, Gabriel Jethro C" printed.
  return a.length >= 2 &&
      a.every(
        (w) => b.any((p) => p == w || (p.length >= 3 && w.startsWith(p))),
      );
}

/// True when [s] can be [age] at the meet: meets use the age on the
/// first day or on 31 Dec, so one year off is fine.
bool _ageFits(NamedSwimmer s, int? age, DateTime today) {
  if (age == null || s.birthDate == null) return true;
  final b = s.birthDate!;
  var years = today.year - b.year;
  if (today.month < b.month || (today.month == b.month && today.day < b.day)) {
    years--;
  }
  return (years - age).abs() <= 1;
}

/// One swim of a club swimmer found in a meet program, for saving on the
/// meet (the card next to the swimmer's name).
typedef GoingSwim = ({String swimmerId, ProgramEntry entry});

/// The swims in [program] of [swimmers] (the meet's "Swimmers going"),
/// in program order. Matched by name and age, whatever team the program
/// lists them under. Relay legs count too.
///
/// With [teamNames], only lanes of those teams are looked at (used when no
/// one is ticked as going, so the whole roster is matched).
List<GoingSwim> matchGoingSwimmers(
  MeetProgram program,
  List<NamedSwimmer> swimmers, {
  List<String>? teamNames,
  DateTime? meetDate,
}) {
  final today = meetDate ?? DateTime.now();
  final byId = {for (final s in swimmers) s.id: s};
  String? find(String printed, int? age) {
    final p = splitPrinted(printed);
    final id = matchName(p.first, p.last, swimmers, const {});
    if (id == null || !_ageFits(byId[id]!, age, today)) return null;
    return id;
  }

  final out = <GoingSwim>[];
  for (final e in program.entries) {
    if (teamNames != null && !isOurTeam(e.team, teamNames)) continue;
    if (e.isRelay) {
      for (final l in e.legs) {
        final id = find(l.$1, l.$2);
        if (id != null) out.add((swimmerId: id, entry: e));
      }
    } else {
      final id = find(e.name, e.age);
      if (id != null) out.add((swimmerId: id, entry: e));
    }
  }
  return out;
}

// ---- Race and ready bench times ----------------------------------------

/// How many heats before a race swimmers are called to the ready bench,
/// by race distance. Batang Pinoy: 12 for 50s, 10 for 100s, 7 for 200s.
class BenchRule {
  const BenchRule({
    this.heats50 = 12,
    this.heats100 = 10,
    this.heats200 = 7,
    this.heatsLonger = 5,
  });
  final int heats50, heats100, heats200, heatsLonger;

  int heatsFor(int distance) => distance <= 50
      ? heats50
      : distance <= 100
      ? heats100
      : distance <= 200
      ? heats200
      : heatsLonger;
}

/// Seconds between one heat finishing and the next starting.
const heatChangeSeconds = 45;

/// Start time of every heat in [program], minutes after midnight, when the
/// session starts at [sessionStart]. Times printed in the program win;
/// heats in between are spread by the slowest seed in each heat.
Map<(String, int), double> heatStarts(MeetProgram program, int? sessionStart) {
  final byHeat = <(String, int), List<ProgramEntry>>{};
  for (final e in program.entries) {
    byHeat.putIfAbsent((e.eventNumber, e.heat), () => []).add(e);
  }
  // A heat lasts about as long as its slowest swimmer, plus the change.
  final slowestInEvent = <String, double>{};
  for (final e in program.entries) {
    final s = e.seedSeconds;
    if (s == null) continue;
    slowestInEvent[e.eventNumber] = math.max(
      slowestInEvent[e.eventNumber] ?? 0,
      s,
    );
  }
  double lengthOf((String, int) heat) {
    final list = byHeat[heat]!;
    var slowest = 0.0;
    var noTime = false;
    for (final e in list) {
      final s = e.seedSeconds;
      if (s == null) {
        noTime = true;
      } else {
        slowest = math.max(slowest, s);
      }
    }
    if (noTime || slowest == 0) {
      final fallback =
          slowestInEvent[heat.$1] ?? _guessSeconds(list.first.distance);
      slowest = math.max(slowest, fallback);
    }
    return (slowest + heatChangeSeconds) / 60;
  }

  final out = <(String, int), double>{};
  double? clock = sessionStart?.toDouble();
  for (final h in program.heats) {
    final printed = byHeat[h]!.first.printedStart;
    if (printed != null) clock = printed.toDouble();
    if (clock == null) continue;
    out[h] = clock;
    clock += lengthOf(h);
  }
  return out;
}

double _guessSeconds(int distance) =>
    distance <= 0 ? 60 : distance * 1.3; // about 1:05 a 50

/// Fills in race and ready bench times for [swims] (all from one
/// program). Without a start time (typed or printed) only the ready
/// bench heat is filled in.
void estimateTimes(
  MeetProgram program,
  List<ProgramSwim> swims,
  int? sessionStart, {
  BenchRule rule = const BenchRule(),
}) {
  final starts = heatStarts(program, sessionStart);
  final heats = program.heats;
  final index = {for (var i = 0; i < heats.length; i++) heats[i]: i};
  for (final s in swims) {
    final key = (s.entry.eventNumber, s.entry.heat);
    final i = index[key]!;
    final start = starts[key];
    s.raceTime = start?.floor();
    final back = i - rule.heatsFor(s.entry.distance);
    if (back < 0) {
      s.benchCall = 'Start of session';
      s.benchTime = sessionStart ?? starts[heats.first]?.floor();
    } else {
      final h = heats[back];
      s.benchCall = 'Event ${h.$1}, Heat ${h.$2}';
      s.benchTime = starts[h]?.floor();
    }
  }
}

/// Reads "Gabriel Tapuro, Titus Sia" or one name per line into names.
List<String> splitNameList(String text) => [
  for (final line in text.split(RegExp(r'[\n;]')))
    if (line.trim().isNotEmpty) line.trim(),
];

// ---- The summary --------------------------------------------------------

/// One uploaded program with the club's swims in it, timed.
class ProgramSection {
  ProgramSection(this.program, this.swims, this.sessionStart);
  final MeetProgram program;
  final List<ProgramSwim> swims;

  /// Typed session start, minutes after midnight (null = not typed).
  final int? sessionStart;

  bool get hasTimes => swims.any((s) => s.raceTime != null);
}

/// "Kieran Christopher Carpio (9)" with a * when listed under another team.
String swimmerLabel(ProgramSwim s) =>
    '${s.swimmer}${s.otherTeam ? '*' : ''}${s.age == null ? '' : ' (${s.age})'}';

/// "Event 501, Heat 11 (about 7:46 AM)".
String benchLabel(ProgramSwim s) => s.benchTime == null
    ? s.benchCall
    : '${s.benchCall} (about ${clockText(s.benchTime!)})';

/// The summary's title line under the heading.
String summarySubtitle(String teamLabel, List<ProgramSection> sections) {
  final swims = [for (final s in sections) ...s.swims];
  final people = {for (final s in swims) normalizeName(s.swimmer)};
  final meet = sections
      .map((s) => s.program.meetName)
      .firstWhere((m) => m.isNotEmpty, orElse: () => '');
  return [
    if (teamLabel.isNotEmpty) teamLabel,
    if (meet.isNotEmpty) meet,
    '${people.length} swimmer${people.length == 1 ? '' : 's'}, '
        '${swims.length} swim${swims.length == 1 ? '' : 's'}',
  ].join(' · ');
}

const _strokeNames = {
  'Free': 'Freestyle',
  'Back': 'Backstroke',
  'Breast': 'Breaststroke',
  'Fly': 'Butterfly',
  'IM': 'IM',
  'Med Relay': 'Medley Relay',
  'Free Relay': 'Freestyle Relay',
};

/// "Event 301 Boys 50m Freestyle 8-9": number, gender, race, then ages.
String eventLabel(ProgramEntry e) {
  final d = describeEvent(e.eventTitle);
  final group = d.ageGroup.trim();
  final g = RegExp(
    r'^(Boys|Girls|Men|Women|Mixed|Male|Female|Open)\b\s*(.*)$',
    caseSensitive: false,
  ).firstMatch(group);
  final gender = g?[1] ?? '';
  final ages = g == null ? group : g[2]!.trim();
  var race = d.race;
  final m = RegExp(r'^(\d+)\s+(.*)$').firstMatch(race);
  if (m != null) race = '${m[1]}m ${_strokeNames[m[2]] ?? m[2]}';
  return [
    'Event ${e.eventNumber}',
    gender,
    race.isEmpty ? e.eventTitle : race,
    ages,
  ].where((p) => p.trim().isNotEmpty).join(' ');
}

/// "Heat 6, Lane 5".
String heatLaneLabel(ProgramEntry e) => 'Heat ${e.heat}, Lane ${e.lane}';

/// Columns of the printed summary (the ready bench goes under the event).
const summaryColumns = ['Swimmer', 'Event', 'Heat and lane', 'Seed time'];

/// Columns of the Excel file.
const summaryCsvColumns = [
  'Swimmer',
  'Event',
  'Heat and lane',
  'Seed time',
  'Go to ready bench',
  'Est. race time',
];

List<String> summaryCells(ProgramSwim s) => [
  swimmerLabel(s),
  eventLabel(s.entry),
  heatLaneLabel(s.entry),
  s.entry.seed,
  benchLabel(s),
  s.raceTime == null ? '' : clockText(s.raceTime!),
];

/// Other-team note for the bottom of the summary, or '' when none.
String otherTeamNote(List<ProgramSection> sections) {
  final names = <String, String>{};
  for (final sec in sections) {
    for (final s in sec.swims) {
      if (s.otherTeam) names.putIfAbsent(s.swimmer, () => s.entry.team);
    }
  }
  if (names.isEmpty) return '';
  return '* Listed under another team in the program: '
      '${names.entries.map((e) => '${e.key} (${e.value})').join('; ')}.';
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A printable page (Save as PDF), landscape, one table per session.
String summaryHtml({
  required String title,
  required String subtitle,
  required List<ProgramSection> sections,
  BenchRule rule = const BenchRule(),
  bool bySwimmer = false,
}) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${_esc(title)}</title><style>')
    ..write('@page{size:landscape;margin:12mm}')
    ..write('body{font-family:Arial,sans-serif;margin:16px;color:#0B1220}')
    ..write(
      'h1{font-size:20px;margin:0 0 4px;text-align:center}p.sub{margin:0 0 14px;color:#555;text-align:center}',
    )
    ..write('h2{font-size:15px;margin:18px 0 6px;text-align:center}')
    ..write(
      'table{border-collapse:collapse;width:100%;font-size:12px;page-break-inside:auto}',
    )
    ..write(
      'tr{page-break-inside:avoid}tr.new td{border-top:2px solid #b8c7e0}td[rowspan]{vertical-align:middle}',
    )
    ..write(
      'th,td{border-bottom:1px solid #ddd;padding:5px 6px;text-align:center;vertical-align:top}',
    )
    ..write('th{background:#eef4ff;font-size:10px;text-transform:uppercase}')
    ..write(
      'td.t{white-space:nowrap}td small{display:block;color:#666;font-size:9px;margin-top:2px}',
    )
    ..write(
      '.foot{font-size:10px;color:#555;margin-top:14px;line-height:1.5;text-align:center}',
    )
    ..write('</style></head><body>')
    ..write('<h1>${_esc(title)}</h1><p class="sub">${_esc(subtitle)}</p>');
  if (bySwimmer) {
    _writeBySwimmer(b, sections);
  }
  for (final sec in bySwimmer ? const <ProgramSection>[] : sections) {
    if (sec.swims.isEmpty) continue;
    final n = sec.swims.length;
    b
      ..write(
        '<h2>${_esc(sec.program.session)} · $n swim${n == 1 ? '' : 's'}</h2>',
      )
      ..write('<table><tr>');
    for (final c in summaryColumns) {
      b.write('<th>${_esc(c)}</th>');
    }
    if (sec.hasTimes) b.write('<th>Est. race time</th>');
    b.write('</tr>');
    for (final s in sec.swims) {
      final c = summaryCells(s);
      b
        ..write('<tr><td><b>${_esc(c[0])}</b></td>')
        ..write(
          '<td>${_esc(c[1])}<small>Go to ready bench: ${_esc(c[4])}</small></td>',
        )
        ..write('<td class="t">${_esc(c[2])}</td>')
        ..write('<td class="t">${_esc(c[3])}</td>');
      if (sec.hasTimes) b.write('<td class="t">${_esc(c[5])}</td>');
      b.write('</tr>');
    }
    b.write('</table>');
  }
  final note = otherTeamNote(sections);
  b
    ..write('<div class="foot">')
    ..write(note.isEmpty ? '' : '${_esc(note)}<br>')
    ..write(
      'Ready bench: ${rule.heats50} heats before for 50s, ${rule.heats100} for '
      '100s, ${rule.heats200} for 200s, ${rule.heatsLonger} for longer races. ',
    )
    ..write(
      'Race times are estimates from the session start time and the seed '
      'times in each heat. Events can run early or late, so watch the board.',
    )
    ..write('</div></body></html>');
  return b.toString();
}

/// Every swim with its session, collated per swimmer: by last name, then
/// first name, then in program order (sessions in upload order).
List<(ProgramSection, ProgramSwim)> swimsBySwimmer(
  List<ProgramSection> sections,
) {
  final all = <(int, ProgramSection, ProgramSwim)>[
    for (final (i, sec) in sections.indexed)
      for (final s in sec.swims) (i, sec, s),
  ];
  String key(ProgramSwim s) {
    final p = splitPrinted(s.entry.isRelay ? s.swimmer : s.entry.name);
    final last = s.entry.isRelay
        ? normalizeName(s.swimmer.split(' ').last)
        : normalizeName(p.last);
    final first = s.entry.isRelay
        ? normalizeName(s.swimmer)
        : normalizeName(p.first);
    return '$last|$first';
  }

  all.sort((a, b) {
    final c = key(a.$3).compareTo(key(b.$3));
    if (c != 0) return c;
    if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
    return a.$3.entry.order.compareTo(b.$3.entry.order);
  });
  return [for (final x in all) (x.$2, x.$3)];
}

/// One table, all sessions, a swimmer's swims together (name shown once).
void _writeBySwimmer(StringBuffer b, List<ProgramSection> sections) {
  final rows = swimsBySwimmer(sections);
  if (rows.isEmpty) return;
  final times = sections.any((s) => s.hasTimes);
  final many = sections.where((s) => s.swims.isNotEmpty).length > 1;
  b
    ..write('<h2>By swimmer · ${rows.length} swims</h2><table><tr>')
    ..write('<th>Swimmer</th>')
    ..write(many ? '<th>Session</th>' : '')
    ..write('<th>Event</th><th>Heat and lane</th><th>Seed time</th>')
    ..write(times ? '<th>Est. race time</th>' : '')
    ..write('</tr>');
  for (var i = 0; i < rows.length; i++) {
    final (sec, s) = rows[i];
    final c = summaryCells(s);
    final first = i == 0 || summaryCells(rows[i - 1].$2)[0] != c[0];
    var span = 1;
    while (first &&
        i + span < rows.length &&
        summaryCells(rows[i + span].$2)[0] == c[0]) {
      span++;
    }
    b.write(first ? '<tr class="new">' : '<tr>');
    if (first) {
      b.write('<td rowspan="$span"><b>${_esc(c[0])}</b></td>');
    }
    if (many) b.write('<td class="t">${_esc(sec.program.session)}</td>');
    b
      ..write(
        '<td>${_esc(c[1])}<small>Go to ready bench: ${_esc(c[4])}</small></td>',
      )
      ..write('<td class="t">${_esc(c[2])}</td>')
      ..write('<td class="t">${_esc(c[3])}</td>');
    if (times) b.write('<td class="t">${_esc(c[5])}</td>');
    b.write('</tr>');
  }
  b.write('</table>');
}

/// The summary as CSV rows (opens in Excel), in program order or, with
/// [bySwimmer], collated per swimmer.
List<List<String>> summaryRows(
  List<ProgramSection> sections, {
  bool bySwimmer = false,
}) => [
  ['Session', ...summaryCsvColumns, 'Team in program'],
  if (bySwimmer)
    for (final (sec, s) in swimsBySwimmer(sections))
      [sec.program.session, ...summaryCells(s), s.entry.team]
  else
    for (final sec in sections)
      for (final s in sec.swims)
        [sec.program.session, ...summaryCells(s), s.entry.team],
];
