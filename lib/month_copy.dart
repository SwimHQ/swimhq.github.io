import 'logic.dart';
import 'models.dart';

/// "Copy from previous month" on a group's Schedule tab.
///
/// The weekly sessions already repeat by themselves, so only last month's
/// day-by-day changes are copied: one-off sessions, and weekly sessions
/// whose time, name, pool or notes were changed for that one day. Each one
/// lands on the same weekday in the same week of the new month (the 2nd
/// Tuesday goes to the 2nd Tuesday). Cancellations are not copied.

/// One change to make in the new month.
class MonthCopyItem {
  MonthCopyItem({required this.from, required this.date, this.targetId});

  /// Last month's session that is copied.
  final TrainingSession from;

  /// The day in the new month it lands on.
  final DateTime date;

  /// The new month's session that gets the same edit. Null means a new
  /// one-off session is added.
  final String? targetId;

  bool get isNew => targetId == null;
}

/// The first day of the month [months] after [d]'s month.
DateTime addMonths(DateTime d, int months) =>
    DateTime(d.year, d.month + months);

/// The [n]th (0 = first) [weekday] of [month], or null when that month
/// has no such day (e.g. no 5th Monday).
DateTime? nthWeekdayOf(DateTime month, int weekday, int n) {
  final first = DateTime(month.year, month.month);
  final offset = (weekday - first.weekday + 7) % 7;
  final day = DateTime(month.year, month.month, 1 + offset + 7 * n);
  return day.month == month.month ? day : null;
}

/// The day in [targetMonth] that matches [d]: same weekday, same week of
/// the month. Null when the target month has no such day.
DateTime? matchingDay(DateTime d, DateTime targetMonth) =>
    nthWeekdayOf(targetMonth, d.weekday, (d.day - 1) ~/ 7);

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool _sameDetails(
  TrainingSession s,
  int start,
  int end,
  String? label,
  String? venue,
  String? notes,
) =>
    s.start == start &&
    s.end == end &&
    s.label == label &&
    s.venue == venue &&
    s.notes == notes;

/// Works out what copying [source] (last month's sessions) into
/// [targetMonth] would change. [target] is the new month's sessions,
/// [weekly] every weekly line of the group (old ones too) and [restDays]
/// the group's and whole club's rest days. Days before [today] are left
/// alone.
List<MonthCopyItem> planMonthCopy({
  required DateTime targetMonth,
  required DateTime today,
  required List<TrainingSession> source,
  required List<TrainingSession> target,
  required List<WeeklySession> weekly,
  required List<RestDay> restDays,
}) {
  final lines = {for (final w in weekly) w.id: w};
  final items = <MonthCopyItem>[];
  bool resting(DateTime d) =>
      restDays.any((r) => !d.isBefore(r.startDate) && !d.isAfter(r.endDate));
  final sorted = [
    ...source,
  ]..sort(byDayThenStart((s) => s.date.millisecondsSinceEpoch, (s) => s.start));
  for (final s in sorted) {
    // Days changed for every group (a holiday, another pool) don't repeat.
    if (s.cancelled || s.dayChanged) continue;
    final day = matchingDay(s.date, targetMonth);
    if (day == null || day.isBefore(today)) continue;
    final sameDay = [
      for (final t in target)
        if (_sameDay(t.date, day)) t,
    ];
    if (s.weeklySessionId == null) {
      // A one-off: add it, unless that day is a rest day or already has
      // a session at the same time (so copying twice adds nothing).
      if (resting(day)) continue;
      if (sameDay.any((t) => t.start == s.start)) continue;
      if (items.any(
        (i) => i.isNew && _sameDay(i.date, day) && i.from.start == s.start,
      )) {
        continue;
      }
      items.add(MonthCopyItem(from: s, date: day));
      continue;
    }
    // A weekly session: copy it only if it was changed for that day.
    final line = lines[s.weeklySessionId];
    if (line == null) continue;
    if (_sameDetails(
      s,
      line.start,
      line.end,
      line.label,
      line.venue,
      line.notes,
    )) {
      continue;
    }
    for (final t in sameDay) {
      if (t.weeklySessionId != s.weeklySessionId || t.cancelled) continue;
      if (_sameDetails(t, s.start, s.end, s.label, s.venue, s.notes)) continue;
      items.add(MonthCopyItem(from: s, date: day, targetId: t.id));
    }
  }
  return items;
}

/// One line for the confirm list, e.g.
/// "Tue 8 Dec  ·  5:00-7:00 PM  ·  PM Swim  ·  new one-off".
String monthCopyLine(MonthCopyItem i) => [
  formatDayShort(i.date),
  timeRange(i.from.start, i.from.end),
  if (i.from.label != null) i.from.label!,
  if (i.from.notes != null) i.from.notes!,
  i.isNew ? 'new one-off' : 'changed day',
].join('  ·  ');
