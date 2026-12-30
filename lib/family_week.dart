import 'logic.dart';
import 'models.dart';

// What a swimmer's week looks like, for the row of seven days on the
// parents' and swimmers' Home tab.

/// What happened, or will happen, on one day.
enum DayKind {
  /// Came to training (or raced).
  attended,
  missed,
  excused,

  /// Training still to come, or not marked yet.
  training,
  meet,

  /// The only training that day was cancelled.
  cancelled,

  /// Nothing on.
  free,
}

/// Training on one day that the family said will be missed.
typedef DayAbsence = ({ScheduleEntry entry, Absence absence});

/// [missing]: what was said with "Can't make it" about that day's training,
/// morning first.
typedef WeekDay = ({DateTime date, DayKind kind, List<DayAbsence> missing});

/// Monday to Sunday of the week [today] is in.
List<WeekDay> swimmerWeek({
  required DateTime today,
  required List<ScheduleEntry> schedule,
  required List<AttendanceRecord> marks,
  required List<ClubEvent> meets,
  Map<String, Absence> absences = const {},
}) {
  final monday = weekStart(today);
  DayKind kindOf(DateTime d) {
    final marked = [
      for (final m in marks)
        if (dateOnly(m.date) == d) m.status,
    ];
    if (marked.any((s) => s != 'absent' && s != 'excused')) {
      return DayKind.attended;
    }
    if (meets.any((m) => !d.isBefore(m.startDate) && !d.isAfter(m.endDate))) {
      return DayKind.meet;
    }
    final sessions = [
      for (final e in schedule)
        if (dateOnly(e.date) == d && !e.isRest) e,
    ];
    if (marked.isNotEmpty) {
      return marked.contains('absent') ? DayKind.missed : DayKind.excused;
    }
    if (sessions.any((e) => !e.isCancelled)) return DayKind.training;
    return sessions.isEmpty ? DayKind.free : DayKind.cancelled;
  }

  // They came after all, so what was said no longer matters.
  final came = {
    for (final m in marks)
      if (m.status != 'absent' && m.status != 'excused') m.sessionId,
  };
  List<DayAbsence> missingOn(DateTime d) => [
    for (final e in schedule)
      if (dateOnly(e.date) == d &&
          !e.isRest &&
          !e.isCancelled &&
          !came.contains(e.sessionId))
        if (absences[e.sessionId] case final said?) (entry: e, absence: said),
  ]..sort((a, b) => (a.entry.start ?? 0).compareTo(b.entry.start ?? 0));

  return [
    for (var i = 0; i < 7; i++)
      () {
        final d = DateTime(monday.year, monday.month, monday.day + i);
        return (date: d, kind: kindOf(d), missing: missingOn(d));
      }(),
  ];
}

/// The rest of the week in words, like "Friday is cancelled. Meet Sat and
/// Sun." or "Training today and Thu."
String weekNote(List<WeekDay> week, DateTime today) {
  final day = dateOnly(today);
  List<DateTime> coming(DayKind kind) => [
    for (final d in week)
      if (d.kind == kind && !d.date.isBefore(day)) d.date,
  ];
  String names(List<DateTime> days) {
    final words = [
      for (final d in days) d == day ? 'today' : weekdayShort(d.weekday),
    ];
    return words.length < 2
        ? words.join()
        : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  final cancelled = coming(DayKind.cancelled);
  final training = coming(DayKind.training);
  final meets = coming(DayKind.meet);
  final parts = [
    if (training.isNotEmpty) 'Training ${names(training)}.',
    if (cancelled.isNotEmpty) 'No training ${names(cancelled)}: cancelled.',
    if (meets.isNotEmpty) 'Meet ${names(meets)}.',
  ];
  return parts.isEmpty ? 'Nothing more this week.' : parts.join(' ');
}

/// How much faster [best] was than the swimmer's best before it in the
/// same event and course, in hundredths. Null for a first time.
int? fasterThanBefore(Iterable<SwimResult> results, SwimResult best) {
  final before = [
    for (final r in results)
      if (r.course == best.course &&
          r.event == best.event &&
          r.date.isBefore(best.date))
        r.timeCs,
  ];
  if (before.isEmpty) return null;
  final gain = before.reduce((a, b) => a < b ? a : b) - best.timeCs;
  return gain > 0 ? gain : null;
}

/// "Today", "Tomorrow" or "Thu 17 Dec".
String dayWord(DateTime d, [DateTime? now]) {
  final today = dateOnly(now);
  final day = dateOnly(d);
  if (day == today) return 'Today';
  if (day == DateTime(today.year, today.month, today.day + 1)) {
    return 'Tomorrow';
  }
  return formatDayShort(day);
}
