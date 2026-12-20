/// Helpers for saving a Team Manager Seasonal Spreadsheet Report (every
/// meet of the season in one PDF; see parseSeasonalReport in hytek.dart).
/// Pure Dart so it can be tested without a browser.
library;

/// A meet already saved in the app (one results upload).
class SavedMeet {
  SavedMeet(this.name, this.start, this.end);
  final String name;
  final DateTime start;
  final DateTime? end;
}

/// The words of a meet name, to compare names printed differently:
/// "2026 3rd ALABANG COUNTRY CLUB GATORS INVITATI" (cut short in the
/// seasonal report) and "2026 3rd Alabang Country Club Gators
/// Invitational" are the same meet.
List<String> meetWords(String name) => name
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim()
    .split(' ')
    .where((w) => w.isNotEmpty)
    .toList();

/// How alike two meet names are, from 0 (nothing alike) to 1 (the same
/// once case and punctuation are ignored, or one is the other cut short).
double meetNameLikeness(String a, String b) {
  final wa = meetWords(a);
  final wb = meetWords(b);
  if (wa.isEmpty || wb.isEmpty) return 0;
  final ja = wa.join(' ');
  final jb = wb.join(' ');
  if (ja == jb) return 1;
  final shorter = ja.length <= jb.length ? ja : jb;
  final longer = ja.length <= jb.length ? jb : ja;
  if (shorter.length >= 8 && longer.startsWith(shorter)) return 1;
  // Words in common; a word cut short at the end ("invitati") counts.
  var common = 0;
  final rest = [...wb];
  for (final w in wa) {
    final i = rest.indexWhere(
      (x) =>
          x == w ||
          (w.length >= 4 && x.startsWith(w)) ||
          (x.length >= 4 && w.startsWith(x)),
    );
    if (i >= 0) {
      common++;
      rest.removeAt(i);
    }
  }
  return common / (wa.length > wb.length ? wa.length : wb.length);
}

/// The meet already in the app that [name] on [date] is, if any: its days
/// include [date] (a day either side is allowed) and its name is alike.
/// When none fits, the seasonal report's meet is saved as a new meet.
SavedMeet? findSavedMeet(String name, DateTime date, List<SavedMeet> saved) {
  SavedMeet? best;
  var bestScore = 0.0;
  for (final m in saved) {
    final from = m.start.subtract(const Duration(days: 1));
    final to = (m.end ?? m.start).add(const Duration(days: 1));
    if (date.isBefore(from) || date.isAfter(to)) continue;
    final score = meetNameLikeness(name, m.name);
    if (score >= 0.6 && score > bestScore) {
      best = m;
      bestScore = score;
    }
  }
  return best;
}

/// One saved time, for working out best times before a meet.
class TimeOnRecord {
  TimeOnRecord({
    required this.id,
    required this.swimmerId,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.timeCs,
    required this.date,
    this.seedCs,
  });
  final String id;
  final String swimmerId;
  final String course;
  final String stroke;
  final int distance;
  final int timeCs;
  final DateTime date;
  final int? seedCs;

  String get eventKey => '$swimmerId|$course|$stroke|$distance';
}

/// For each time in [targets] that has no seed time: the swimmer's best
/// time in the same event and pool from BEFORE [meetStart] (Miguel: a meet
/// in June only looks at best times from before that day in June), taken
/// from [all]. Times with no earlier swim get none (they score 0 for Most
/// improved). Keyed by the time's id.
Map<String, int> bestsBeforeMeet({
  required List<TimeOnRecord> targets,
  required List<TimeOnRecord> all,
  required DateTime meetStart,
}) {
  final best = <String, int>{};
  for (final t in all) {
    if (!t.date.isBefore(meetStart)) continue;
    final old = best[t.eventKey];
    if (old == null || t.timeCs < old) best[t.eventKey] = t.timeCs;
  }
  return {
    for (final t in targets)
      if (t.seedCs == null && best[t.eventKey] != null) t.id: best[t.eventKey]!,
  };
}
