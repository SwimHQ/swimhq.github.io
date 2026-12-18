// "Check times": looks through a club's saved meet times for ones that
// are probably wrong, so a coach can fix them. A wrong time can come from
// a results file that was typed in by hand (a digit swapped, two events
// mixed up), from the wrong course being picked on upload, or from two
// uploads of the same meet that don't agree.
//
// Pure Dart (no database), so it can be tested on its own.

import 'models.dart';

/// One saved time, with what the checks need to know about it.
class CheckedTime {
  CheckedTime({
    required this.id,
    required this.swimmerId,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.timeCs,
    required this.meetName,
    required this.date,
    this.endDate,
    this.importId,
    this.fileName,
    this.checkedOk = false,
  });

  final String id;
  final String swimmerId;
  final String course; // lcm or scm
  final String stroke;
  final int distance;
  final int timeCs;
  final String meetName;
  final DateTime date;
  final DateTime? endDate;

  /// The upload this time came from (null when typed in by hand).
  final String? importId;

  /// The name of the uploaded file, for showing where it came from.
  final String? fileName;

  /// True once a coach said "This time is right": it isn't listed again.
  final bool checkedOk;

  DateTime get lastDay => endDate ?? date;
  SwimEvent get event => SwimEvent(stroke, distance);

  /// The same swimmer, event and pool.
  String get key => '$swimmerId|$course|$stroke|$distance';
}

/// Why a time is listed.
enum TimeProblem {
  /// Faster than the world record: it can't be right.
  fasterThanWorldRecord,

  /// Much faster than every swim the swimmer did after it in the same
  /// event, so it is probably a typing mistake or the wrong event.
  muchFasterThanLater,

  /// Much slower than the swimmer's other times in that event.
  muchSlower,

  /// Two uploads of the same meet give this swimmer different times in
  /// the same event.
  uploadsDisagree,
}

/// A time that is probably wrong.
class TimeIssue {
  TimeIssue(this.problem, this.time, {this.other});
  final TimeProblem problem;
  final CheckedTime time;

  /// For [TimeProblem.uploadsDisagree]: the time from the other upload.
  /// For the others: the swimmer's time it was compared with.
  final CheckedTime? other;
}

// Men's world records (the fastest anyone has swum), in hundredths, a
// little rounded down so a new record never shows up as a mistake.
const _worldRecordsLcm = {
  'free': {
    50: 2070,
    100: 4600,
    200: 10100,
    400: 21800,
    800: 44900,
    1500: 86500,
  },
  'back': {50: 2330, 100: 5100, 200: 11050},
  'breast': {50: 2570, 100: 5630, 200: 12400},
  'fly': {50: 2200, 100: 4900, 200: 10900},
  'im': {200: 11300, 400: 24000},
};
const _worldRecordsScm = {
  'free': {50: 1970, 100: 4440, 200: 9840, 400: 21000, 800: 43900, 1500: 84000},
  'back': {50: 2190, 100: 4780, 200: 10450},
  'breast': {50: 2470, 100: 5470, 200: 11900},
  'fly': {50: 2110, 100: 4720, 200: 10580},
  'im': {100: 4880, 200: 10780, 400: 23250},
};

/// The world record in [course] for [stroke] [distance], rounded down,
/// or null for an event without one.
int? worldRecordCs(String course, String stroke, int distance) =>
    (course == 'scm' ? _worldRecordsScm : _worldRecordsLcm)[stroke]?[distance];

/// How much faster (as a share) a time must be than every later swim to
/// be listed: 0.12 = 12%.
const fasterShare = 0.12;

/// How much slower than the swimmer's best a time must be to be listed:
/// 1.6 = 60% slower.
const slowerFactor = 1.6;

/// Words that don't tell two meets apart.
const _commonWords = {
  'the',
  'of',
  'and',
  'at',
  'meet',
  'swim',
  'swimming',
  'sc',
  'lc',
  'scm',
  'lcm',
  'short',
  'long',
  'course',
  'championship',
  'championships',
  'leg',
};

Set<String> _meetWords(String name) => {
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
    if (w.isNotEmpty &&
        !_commonWords.contains(w) &&
        !RegExp(r'^\d{4}$').hasMatch(w))
      w,
};

/// True when two meet names are probably the same meet ("PAI ABC Short
/// Course Leg 1 2026" and "PAI ABC SHORT COURSE LEG 1 2026"). Numbers
/// must match, so "Leg 1" and "Leg 2" are different meets.
bool sameMeetName(String a, String b) {
  final x = _meetWords(a);
  final y = _meetWords(b);
  if (x.isEmpty || y.isEmpty) return false;
  final nx = x.where((w) => RegExp(r'\d').hasMatch(w)).toSet();
  final ny = y.where((w) => RegExp(r'\d').hasMatch(w)).toSet();
  if (nx.isNotEmpty &&
      ny.isNotEmpty &&
      !nx.containsAll(ny) &&
      !ny.containsAll(nx)) {
    return false;
  }
  final shared = x.intersection(y).length;
  final smaller = x.length < y.length ? x.length : y.length;
  return shared >= 2 && shared * 3 >= smaller * 2;
}

bool _overlap(CheckedTime a, CheckedTime b) =>
    !a.date.isAfter(b.lastDay) && !b.date.isAfter(a.lastDay);

/// Every time in [times] that is probably wrong, most serious first.
/// Times a coach already marked as right are left out.
List<TimeIssue> findTimeIssues(List<CheckedTime> times) {
  final byKey = <String, List<CheckedTime>>{};
  for (final t in times) {
    (byKey[t.key] ??= []).add(t);
  }
  final issues = <TimeIssue>[];
  final listed = <String>{}; // one reason per time

  void add(TimeIssue i) {
    if (i.time.checkedOk || !listed.add(i.time.id)) return;
    issues.add(i);
  }

  for (final list in byKey.values) {
    list.sort((a, b) {
      final d = a.date.compareTo(b.date);
      return d != 0 ? d : a.timeCs.compareTo(b.timeCs);
    });

    for (final t in list) {
      final wr = worldRecordCs(t.course, t.stroke, t.distance);
      if (wr != null && t.timeCs < wr) {
        add(TimeIssue(TimeProblem.fasterThanWorldRecord, t));
      }
    }

    // Two uploads of the same meet that don't agree: a time that the
    // other upload of that meet doesn't have. Prelims and finals come
    // from the same upload, so they don't count against each other.
    for (final t in list) {
      final others = [
        for (final x in list)
          if (x.importId != t.importId &&
              (x.importId != null || t.importId != null) &&
              _overlap(t, x) &&
              sameMeetName(t.meetName, x.meetName))
            x,
      ];
      if (others.isEmpty || others.any((x) => x.timeCs == t.timeCs)) continue;
      final nearest = others.reduce(
        (a, b) =>
            (a.timeCs - t.timeCs).abs() <= (b.timeCs - t.timeCs).abs() ? a : b,
      );
      add(TimeIssue(TimeProblem.uploadsDisagree, t, other: nearest));
    }

    // Much faster than everything after it: young swimmers drop time
    // quickly, but they don't then swim 12% slower in every later meet.
    for (var i = 0; i < list.length; i++) {
      final t = list[i];
      final later = [
        for (final x in list.skip(i + 1))
          if (x.date.isAfter(t.lastDay)) x,
      ];
      if (later.isEmpty) continue;
      final nextBest = later.reduce((a, b) => a.timeCs <= b.timeCs ? a : b);
      if (t.timeCs < nextBest.timeCs * (1 - fasterShare)) {
        add(TimeIssue(TimeProblem.muchFasterThanLater, t, other: nextBest));
      }
    }

    // Much slower than the swimmer's best (and than their usual times):
    // often a time from another event or the wrong distance.
    if (list.length >= 2) {
      final sorted = [for (final t in list) t.timeCs]..sort();
      final best = list.reduce((a, b) => a.timeCs <= b.timeCs ? a : b);
      final middle = sorted[sorted.length ~/ 2];
      for (final t in list) {
        if (t.timeCs > best.timeCs * slowerFactor && t.timeCs > middle * 1.3) {
          add(TimeIssue(TimeProblem.muchSlower, t, other: best));
        }
      }
    }
  }

  int rank(TimeProblem p) => switch (p) {
    TimeProblem.fasterThanWorldRecord => 0,
    TimeProblem.uploadsDisagree => 1,
    TimeProblem.muchFasterThanLater => 2,
    TimeProblem.muchSlower => 3,
  };
  issues.sort((a, b) {
    final r = rank(a.problem).compareTo(rank(b.problem));
    if (r != 0) return r;
    final k = a.time.key.compareTo(b.time.key);
    return k != 0 ? k : a.time.date.compareTo(b.time.date);
  });
  return issues;
}
