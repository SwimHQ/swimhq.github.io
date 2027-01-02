// Small rules used by the screens, kept here (away from the screens) so the
// automatic tests in test/logic_test.dart can check them.

import 'dart:math';

import 'attendance_rules.dart';
import 'improvement_rule.dart';
import 'season_rules.dart';
import 'models.dart';

/// Age in whole years on [on] (today if left out).
int ageOn(DateTime birth, [DateTime? on]) {
  final d = on ?? DateTime.now();
  var age = d.year - birth.year;
  if (d.month < birth.month || (d.month == birth.month && d.day < birth.day)) {
    age--;
  }
  return age;
}

/// "Age 14  ·  Born 8 Dec 2011  ·  Male", under a swimmer's name.
String swimmerDetailsLine(Swimmer s, [DateTime? today]) => [
  'Age ${ageOn(s.birthDate, today)}',
  'Born ${formatDate(s.birthDate)}',
  s.gender == 'male' ? 'Male' : 'Female',
].join('  ·  ');

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A date written like "26 Nov 2026".
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// A meet's days: "21 Nov 2026", "2-4 Oct 2026", "30 Sep - 2 Oct 2026"
/// or "30 Dec 2026 - 1 Jan 2027". [end] is null (or the same day) for a
/// one-day meet.
String formatDateRange(DateTime start, DateTime? end) {
  if (end == null || !end.isAfter(start)) return formatDate(start);
  if (start.year != end.year) {
    return '${formatDate(start)} - ${formatDate(end)}';
  }
  if (start.month != end.month) {
    return '${start.day} ${_months[start.month - 1]} - ${formatDate(end)}';
  }
  return '${start.day}-${formatDate(end)}';
}

/// A date the way the database wants it: "2026-11-26".
String dbDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}'
    '-${d.day.toString().padLeft(2, '0')}';

/// Active groups sorted highest level first, then by name.
List<Group> sortGroups(Iterable<Group> groups) {
  final list = groups.where((g) => !g.archived).toList()
    ..sort((a, b) {
      final byLevel = b.level.compareTo(a.level);
      return byLevel != 0
          ? byLevel
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return list;
}

/// A parent's children by their group's level, highest first, then by first
/// name. [levels] is each group's level by its id; children without a group
/// come last.
List<Swimmer> childrenByLevel(
  Iterable<Swimmer> children,
  Map<String, int> levels,
) {
  return [...children]..sort((a, b) {
    final levelA = levels[a.currentGroupId];
    final levelB = levels[b.currentGroupId];
    if (levelA != levelB) {
      if (levelA == null) return 1;
      if (levelB == null) return -1;
      return levelB.compareTo(levelA);
    }
    final byName = a.firstName.toLowerCase().compareTo(
      b.firstName.toLowerCase(),
    );
    return byName != 0 ? byName : a.id.compareTo(b.id);
  });
}

/// The group(s) one step up from [from]: the active groups at the next
/// higher level. Empty for the top group. Two groups may share a level,
/// so this can return more than one.
List<Group> groupsOneUp(Group from, Iterable<Group> all) {
  final higher = all.where((g) => !g.archived && g.level > from.level);
  if (higher.isEmpty) return [];
  final next = higher.map((g) => g.level).reduce((a, b) => a < b ? a : b);
  return sortGroups(higher.where((g) => g.level == next));
}

/// The group(s) one step down from [from]. Empty for the bottom group.
List<Group> groupsOneDown(Group from, Iterable<Group> all) {
  final lower = all.where((g) => !g.archived && g.level < from.level);
  if (lower.isEmpty) return [];
  final next = lower.map((g) => g.level).reduce((a, b) => a > b ? a : b);
  return sortGroups(lower.where((g) => g.level == next));
}

/// [groups] (strongest first) with new levels: 1 for the last one, one more
/// for each step up. [shares] says which ones have the level of the group
/// above them.
List<Group> _numbered(List<Group> groups, List<bool> shares) {
  final out = <Group>[];
  var level = 1;
  for (var i = groups.length - 1; i >= 0; i--) {
    out.insert(0, groups[i].withLevel(level));
    if (!shares[i]) level++;
  }
  return out;
}

List<bool> _shares(List<Group> groups) => [
  for (var i = 0; i < groups.length; i++)
    i > 0 && groups[i - 1].level == groups[i].level,
];

/// The groups (strongest first) after the one at [from] was dragged to
/// place [to]. Dropped between two groups that share a level, it joins them.
List<Group> moveGroup(List<Group> groups, int from, int to) {
  if (from == to) return groups;
  final list = [...groups];
  final shares = _shares(groups);
  final wasSharing = shares.removeAt(from);
  final group = list.removeAt(from);
  // The next one now leads the groups that shared the moved one's level.
  if (!wasSharing && from < shares.length) shares[from] = false;
  shares.insert(to, to < list.length && shares[to]);
  list.insert(to, group);
  return _numbered(list, shares);
}

/// The groups after the one at [index] got the level of the group above it
/// ([share]), or a level below it.
List<Group> shareLevel(List<Group> groups, int index, {required bool share}) =>
    _numbered(groups, _shares(groups)..[index] = share);

/// "#0047AB" or "0047ab" as a full colour number; null when it isn't one.
int? readHexColour(String text) {
  final match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(text.trim());
  return match == null ? null : 0xFF000000 | int.parse(match[1]!, radix: 16);
}

/// Plain words for a move direction from the database.
String directionLabel(String direction) => switch (direction) {
  'joined' => 'Joined',
  'up' => 'Moved up',
  'down' => 'Moved down',
  'sideways' => 'Moved',
  'left_club' => 'Left the club',
  _ => direction,
};

// ---------- Training schedules ----------

/// Day names, Monday first (the database uses 1 = Monday ... 7 = Sunday).
const weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Orders things by day, then by start time (minutes after midnight), so
/// each day reads morning to evening. Items with no start time (rest days)
/// come first in their day.
int Function(T, T) byDayThenStart<T>(
  int Function(T) day,
  int? Function(T) start,
) => (a, b) {
  final byDay = day(a).compareTo(day(b));
  if (byDay != 0) return byDay;
  return (start(a) ?? -1).compareTo(start(b) ?? -1);
};

/// "Mon", "Tue"... for weekday 1 to 7.
String weekdayShort(int weekday) => weekdayNames[weekday - 1].substring(0, 3);

/// Minutes after midnight the way the database wants them: "16:30".
String dbTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// Minutes after midnight for people: "4:30 PM".
String formatTime(int minutes) {
  final h = minutes ~/ 60;
  final m = (minutes % 60).toString().padLeft(2, '0');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$m ${h < 12 ? 'AM' : 'PM'}';
}

/// "4:30-7:00 PM", or "11:00 AM-1:00 PM" when it crosses noon.
String timeRange(int start, int end) {
  final a = formatTime(start);
  final b = formatTime(end);
  if (a.substring(a.length - 2) == b.substring(b.length - 2)) {
    return '${a.substring(0, a.length - 3)}-$b';
  }
  return '$a-$b';
}

/// "Sign up by Fri 8 Jan", or that it closed.
String signUpByText(DateTime day) => day.isBefore(dateOnly())
    ? 'Sign-up closed ${formatDayShort(day)}'
    : 'Sign up by ${formatDayShort(day)}';

/// A date written like "Thu 27 Nov".
String formatDayShort(DateTime d) =>
    '${weekdayShort(d.weekday)} ${d.day} ${_months[d.month - 1]}';

/// Today's date with no time of day.
DateTime dateOnly([DateTime? d]) {
  final x = d ?? DateTime.now();
  return DateTime(x.year, x.month, x.day);
}

// ---------- Birthdays ----------

/// A coach's name and birthday, from their profile.
typedef CoachBirthday = ({String name, DateTime birthDate});

/// Someone's next birthday: their name as it shows in lists, whether they
/// are a coach, the day it falls on and the age they turn.
typedef UpcomingBirthday = ({
  String name,
  bool coach,
  DateTime date,
  int turning,
});

/// The day a birthday falls on in [year]. A 29 Feb birthday is kept on
/// 28 Feb in years that have no 29 Feb.
DateTime birthdayIn(DateTime birth, int year) {
  if (birth.month == 2 && birth.day == 29) {
    final leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    if (!leap) return DateTime(year, 2, 28);
  }
  return DateTime(year, birth.month, birth.day);
}

/// The next [count] birthdays of the club's swimmers and [coaches] from
/// [today] (today counts), soonest first. People with a birthday on the
/// same day are sorted A to Z. Once this month runs out it carries on into
/// the next months. Swimmers who left are skipped.
List<UpcomingBirthday> upcomingBirthdays(
  Iterable<Swimmer> swimmers, {
  Iterable<CoachBirthday> coaches = const [],
  DateTime? today,
  int count = 5,
}) {
  final day = dateOnly(today);
  final list = <UpcomingBirthday>[];
  void add(String name, bool coach, DateTime birth) {
    var next = birthdayIn(birth, day.year);
    if (next.isBefore(day)) next = birthdayIn(birth, day.year + 1);
    list.add((
      name: name,
      coach: coach,
      date: next,
      turning: next.year - birth.year,
    ));
  }

  for (final s in swimmers.where((s) => s.active)) {
    add(s.listName, false, s.birthDate);
  }
  for (final c in coaches) {
    add(c.name, true, c.birthDate);
  }
  list.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0
        ? byDate
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return list.take(count).toList();
}

// ---------- Attendance ----------

/// The attendance marks, in the order the coach screen shows them, with
/// the one-letter button and the full name.
const attendanceStatuses = [
  'present',
  'competition',
  'absent',
  'late',
  'early_up',
  'dnf',
  'excused',
];

/// "P", "C", "A", "L", "U", "D", "E" for the coach's buttons.
String attendanceLetter(String status) => switch (status) {
  'present' => 'P',
  'competition' => 'C',
  'absent' => 'A',
  'late' => 'L',
  'early_up' => 'U',
  'dnf' => 'D',
  'excused' => 'E',
  _ => '?',
};

/// "Present", "Early-Up"... for people.
String attendanceLabel(String status) => switch (status) {
  'present' => 'Present',
  'competition' => 'Competition',
  'absent' => 'Absent',
  'late' => 'Late',
  'early_up' => 'Early-Up',
  'dnf' => 'Did not finish',
  'excused' => 'Excused',
  _ => status,
};

/// The club's reasons for an Excused mark.
List<String> get excuseReasons => AttendanceRules.shown.reasonKeys;

/// "Medical", "School", "Family" or the club's own name for it.
String excuseLabel(String reason) => AttendanceRules.shown.reasonLabel(reason);

/// What an extra session ("Some swimmers" on the schedule, e.g. varsity AM)
/// is worth when the swimmer comes: half a session attended, out of half a
/// session. They are optional, so missing one isn't counted at all.
const extraSessionWorth = 0.5;

/// "9", "8.5" or "8.25".
String halfCount(num n) => n == n.roundToDouble()
    ? '${n.round()}'
    : n.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

/// Totals for a list of marks.
class AttendanceSummary {
  AttendanceSummary([
    Iterable<String> statuses = const [],
    this.onTimeOnly = false,
    AttendanceRules? rules,
  ]) : rules = rules ?? AttendanceRules.shown {
    for (final s in statuses) {
      add(s);
    }
  }

  /// Totals for one swimmer's marks, with extra sessions counted as half.
  factory AttendanceSummary.of(
    Iterable<AttendanceRecord> records, [
    AttendanceRules? rules,
  ]) {
    final s = AttendanceSummary(const [], false, rules);
    for (final r in records) {
      s.add(r.status, extra: r.isExtra);
    }
    return s;
  }

  /// What the club's marks count for.
  final AttendanceRules rules;

  /// Adds [times] marks of [status]. [extra]: at extra (optional) sessions.
  void add(String status, {int times = 1, bool extra = false}) {
    if (times <= 0) return;
    if (extra && status == 'absent') return; // optional, so not missed
    counts[status] = (counts[status] ?? 0) + times;
    var p = rules.points(status);
    final onTime = status == 'present' || status == 'competition';
    if (p != null) marks += times;
    if (extra && p != null) {
      extras += times;
      // On time only: late to an optional session is left out, not missed.
      if (onTimeOnly && !onTime) return;
      points += extraSessionWorth * times;
      counted += extraSessionWorth * times;
      return;
    }
    // On time only: Late, Early-Up and Did not finish count as 0.
    if (onTimeOnly && p != null && !onTime) p = 0;
    if (p != null) {
      points += p * times;
      counted += times;
    }
  }

  /// Count only Present and Competition (for end-of-year awards). The
  /// counts are the same, only [points] and [percent] change.
  final bool onTimeOnly;

  final Map<String, int> counts = {};
  double points = 0;

  /// What [points] is out of: 1 for each mark but Excused, or
  /// [extraSessionWorth] at an extra session.
  double counted = 0;

  /// How many marks count (all but Excused), extra sessions included.
  int marks = 0;

  /// How many of [marks] were at extra sessions.
  int extras = 0;

  int count(String status) => counts[status] ?? 0;

  /// The attendance percentage, rounded, or null when nothing counts yet.
  int? get percent => counted == 0 ? null : (points * 100 / counted).round();
}

/// After login, does the home screen open the person's club straight
/// away? Yes for a swimmer or parent with exactly one club membership
/// ([roles] has one entry per club). Coaches and anyone in two or more
/// clubs pick from the list.
bool opensStraightToClub(List<String?> roles) =>
    roles.length == 1 && (roles.first == 'swimmer' || roles.first == 'parent');

/// The Monday of the week [d] is in (weeks run Monday to Sunday).
DateTime weekStart(DateTime d) =>
    dateOnly(d).subtract(Duration(days: d.weekday - 1));

/// This week's attendance for a parent's child summary card, like "3/6":
/// points from this week's marks (Late, Early-Up and Did not finish usually
/// count as half, so "2.5/6") out of this week's training sessions. Cancelled
/// sessions, rest days and Excused sessions are left out. Extra sessions
/// add half to both sides, once the swimmer has come. [week] is the
/// swimmer's schedule and [marks] their attendance, both for this week.
String weekAttendance(
  List<ScheduleEntry> week,
  List<AttendanceRecord> marks, [
  AttendanceRules? rules,
]) {
  final excused = {
    for (final m in marks)
      if (m.status == 'excused') m.sessionId,
  };
  final sessions = week
      .where(
        (e) =>
            !e.isRest &&
            !e.isCancelled &&
            !e.isExtra &&
            !excused.contains(e.sessionId),
      )
      .length;
  final usual = AttendanceSummary.of(marks.where((m) => !m.isExtra), rules);
  final extra = AttendanceSummary.of(marks.where((m) => m.isExtra), rules);
  // A mark for a session not on the schedule still counts, so the total is
  // never less than the marks.
  final total = max(sessions.toDouble(), usual.counted) + extra.counted;
  return '${halfCount(usual.points + extra.points)}/${halfCount(total)}';
}

/// Sessions the swimmer came to (Present, Competition, Late, Early-Up or
/// Did not finish): the marks that count, less Absent.
int trainedCount(AttendanceSummary s) => s.marks - s.count('absent');

/// "Present 20 · Late 3 · Early-Up 1 · Absent 2" (only the marks there are).
String marksBreakdown(AttendanceSummary s) => [
  for (final st in const [
    'present',
    'competition',
    'late',
    'early_up',
    'dnf',
    'absent',
    'excused',
  ])
    if (s.count(st) > 0) '${attendanceLabel(st)} ${s.count(st)}',
].join(' · ');

/// "Trained 24 of 26 · Late / Early-Up count as half" (the second part only
/// when there are Late, Early-Up or Did not finish marks). On time only:
/// "On time 20 of 26 · Trained 24". Ends with " · 2 extra (half each)" when
/// some of them were extra sessions. [sayHalf] false leaves out the part
/// about halves, where the screen already says it.
String trainedLine(AttendanceSummary s, {bool sayHalf = true}) {
  final half = s.count('late') + s.count('early_up') + s.count('dnf');
  final extra = s.extras > 0 ? ' · ${s.extras} extra (half each)' : '';
  if (s.onTimeOnly) {
    final onTime = s.count('present') + s.count('competition');
    return 'On time $onTime of ${s.marks} · Trained ${trainedCount(s)}$extra';
  }
  return 'Trained ${trainedCount(s)} of ${s.marks}'
      '${sayHalf && half > 0 ? ' · Late / Early-Up ${s.rules.partCounts}' : ''}$extra';
}

/// The first session in [entries] that is going ahead and hasn't finished
/// by [now] (rest days and cancelled sessions are skipped).
ScheduleEntry? nextSession(List<ScheduleEntry> entries, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final today = dateOnly(n);
  final nowMinutes = n.hour * 60 + n.minute;
  for (final e in entries) {
    if (e.isRest || e.isCancelled) continue;
    if (e.date.isBefore(today)) continue;
    if (e.date == today && e.end != null && e.end! <= nowMinutes) continue;
    return e;
  }
  return null;
}

/// Can a coach mark (or change) a session on [sessionDate] today?
/// Only on or after the day, and for the club's number of days after it
/// (usually 7) unless head coach.
bool canMarkAttendance(
  DateTime sessionDate, {
  required bool isHeadCoach,
  DateTime? today,
}) {
  final t = dateOnly(today);
  final d = dateOnly(sessionDate);
  if (d.isAfter(t)) return false;
  final days = AttendanceRules.shown.editDays;
  return isHeadCoach || !d.isBefore(DateTime(t.year, t.month, t.day - days));
}

/// Whether a swimmer or parent can still say "Can't make it" for this
/// line of the schedule: a real session that hasn't ended yet.
bool canReportAbsence(ScheduleEntry e, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final end = e.end;
  if (e.sessionId == null || e.isRest || e.isCancelled || end == null) {
    return false;
  }
  return DateTime(
    e.date.year,
    e.date.month,
    e.date.day,
    end ~/ 60,
    end % 60,
  ).isAfter(t);
}

/// What a family told the coaches about a session the swimmer can't make:
/// the reason (one of [excuseReasons]) and their message, if any.
typedef Absence = ({String reason, String? note});

/// "Can't make it (School): exam until 5 PM".
String absenceText(Absence a) =>
    'Can\'t make it (${excuseLabel(a.reason)})'
    '${a.note == null ? '' : ': ${a.note}'}';

/// Only what was said: "School - Exam until 5 PM".
String absenceReason(Absence a) =>
    '${excuseLabel(a.reason)}${a.note == null ? '' : ' - ${a.note}'}';

/// The sessions still waiting for attendance: not cancelled, with
/// swimmers, nobody marked, and already started (by [now]). Newest first.
List<SessionOverview> needsAttendance(
  Iterable<SessionOverview> sessions, {
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final today = dateOnly(n);
  final minutes = n.hour * 60 + n.minute;
  final list =
      sessions.where((s) {
        if (s.cancelled || s.isMarked || s.swimmers == 0) return false;
        final d = dateOnly(s.date);
        return d.isBefore(today) || (d == today && s.start <= minutes);
      }).toList()..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.start.compareTo(a.start);
      });
  return list;
}

// ---------- Attendance dashboard ----------

/// The periods the coach dashboard can show.
const dashboardPeriods = ['week', 'month', 'season'];

/// "This week", "This month", "This season".
String dashboardPeriodLabel(String period) => switch (period) {
  'week' => 'This week',
  'month' => 'This month',
  _ => 'This season',
};

/// The first day of [period] on [today]: Monday of this week, the 1st of
/// this month, or the first day of the club's season.
DateTime dashboardPeriodStart(String period, [DateTime? today]) {
  final t = dateOnly(today);
  return switch (period) {
    'week' => t.subtract(Duration(days: t.weekday - 1)),
    'month' => DateTime(t.year, t.month, 1),
    _ => SeasonRules.shown.start(t),
  };
}

/// The month [monthsBack] months before [today]'s month (0 = this month),
/// as its first day and its last day. This month stops at [today].
(DateTime, DateTime) dashboardMonth(int monthsBack, [DateTime? today]) {
  final t = dateOnly(today);
  final start = DateTime(t.year, t.month - monthsBack, 1);
  final end = DateTime(start.year, start.month + 1, 0); // last day
  return (start, end.isAfter(t) ? t : end);
}

/// "November 2026".
String monthLabel(DateTime d) => '${_monthNames[d.month - 1]} ${d.year}';

/// One group's (or one swimmer's) attendance for the dashboard.
class AttendanceRate {
  AttendanceRate({
    required this.id,
    required this.name,
    this.level,
    this.colour,
    this.groupName,
    bool onTimeOnly = false,
  }) : summary = AttendanceSummary(const [], onTimeOnly);
  final String id;
  final String name;
  final int? level; // groups: their level; swimmers: their current group's
  final String? colour;
  final String? groupName; // swimmers: their current group
  final AttendanceSummary summary;
}

/// The coach dashboard's numbers, worked out from the rows of
/// club_attendance_summary.
class AttendanceDashboardData {
  /// With [onTimeOnly], Late / Early-Up / Did not finish count as 0
  /// instead of half, for "On time only" (end-of-year awards).
  ///
  /// With [groupIds], only those groups' sessions count, combined as one
  /// result (e.g. Seniors + Juniors 2): [club] is then their total, and
  /// swimmers are ranked on their marks at those sessions. Null or empty
  /// means every group.
  ///
  /// Swimmers in [leftOut] (they train with another club) are in none of
  /// the totals, percentages or lists.
  ///
  /// Swimmers in [unlisted] (they are inactive now) aren't in the lists. The
  /// days they came before that still count, like for swimmers who left.
  AttendanceDashboardData(
    Iterable<AttendanceCountRow> rows, {
    this.onTimeOnly = false,
    Set<String>? groupIds,
    Set<String> leftOut = const {},
    Set<String> unlisted = const {},
  }) : club = AttendanceSummary(const [], onTimeOnly) {
    final combine = groupIds != null && groupIds.isNotEmpty;
    final groupById = <String, AttendanceRate>{};
    final swimmerById = <String, AttendanceRate>{};
    for (final r in rows) {
      if (combine && !groupIds.contains(r.groupId)) continue;
      if (leftOut.contains(r.swimmerId)) continue;
      final group = groupById.putIfAbsent(
        r.groupId,
        () => AttendanceRate(
          id: r.groupId,
          name: r.groupName,
          level: r.groupLevel,
          colour: r.groupColour,
          onTimeOnly: onTimeOnly,
        ),
      );
      _addCounts(group.summary, r);
      // Groups like Alumni / Masters still show under "By group", but
      // don't count in the club % and their swimmers aren't ranked.
      // A left-out group the coach picked on purpose does count.
      if (combine || !r.groupLeftOut) _addCounts(club, r);
      if (!r.active) continue; // swimmers who left aren't listed
      if (unlisted.contains(r.swimmerId)) continue;
      if (r.currentGroupLeftOut) continue;
      final swimmer = swimmerById.putIfAbsent(
        r.swimmerId,
        () => AttendanceRate(
          id: r.swimmerId,
          name: r.swimmerName,
          level: r.currentGroupLevel,
          colour: r.currentGroupColour,
          groupName: r.currentGroupName,
          onTimeOnly: onTimeOnly,
        ),
      );
      _addCounts(swimmer.summary, r);
    }
    groups = groupById.values.toList()
      ..sort((a, b) {
        final byLevel = (b.level ?? 0).compareTo(a.level ?? 0);
        return byLevel != 0 ? byLevel : a.name.compareTo(b.name);
      });
    final listed = swimmerById.values
        .where((s) => s.summary.percent != null)
        .toList();
    // Ties on the percentage go to whoever has more sessions marked, as
    // that's more proof: 4 of 4 beats 1 of 1, and 0 of 4 is lower than
    // 0 of 1. Then by name.
    swimmers = listed.toList()
      ..sort((a, b) {
        final byRate = _rate(a).compareTo(_rate(b));
        if (byRate != 0) return byRate;
        final byMarks = b.summary.marks.compareTo(a.summary.marks);
        return byMarks != 0 ? byMarks : a.name.compareTo(b.name);
      });
    highestFirst = listed.toList()
      ..sort((a, b) {
        final byRate = _rate(b).compareTo(_rate(a));
        if (byRate != 0) return byRate;
        final byMarks = b.summary.marks.compareTo(a.summary.marks);
        return byMarks != 0 ? byMarks : a.name.compareTo(b.name);
      });
  }

  /// Whether only Present and Competition count (see the constructor).
  final bool onTimeOnly;

  /// The whole club together.
  final AttendanceSummary club;

  /// Every group with marks in the period, top level first.
  late final List<AttendanceRate> groups;

  /// Swimmers still in the club with marks that count, lowest first.
  late final List<AttendanceRate> swimmers;

  /// The same swimmers, highest first.
  late final List<AttendanceRate> highestFirst;

  /// Swimmers who were Late and/or Early-Up. [which] is 'both' (either),
  /// 'late' or 'early_up'. Most times first, then by name.
  List<AttendanceRate> lateOrEarlyUp([String which = 'both']) {
    int times(AttendanceRate s) => switch (which) {
      'late' => s.summary.count('late'),
      'early_up' => s.summary.count('early_up'),
      _ => s.summary.count('late') + s.summary.count('early_up'),
    };
    return highestFirst.where((s) => times(s) > 0).toList()..sort((a, b) {
      final byTimes = times(b).compareTo(times(a));
      return byTimes != 0 ? byTimes : a.name.compareTo(b.name);
    });
  }

  bool get isEmpty => groups.isEmpty;

  static double _rate(AttendanceRate r) => r.summary.points / r.summary.counted;

  static void _addCounts(AttendanceSummary s, AttendanceCountRow r) {
    r.counts.forEach((status, n) => s.add(status, times: n, extra: r.isExtra));
  }
}

/// The club's attendance goal: below this percentage is shown in red.
int get lowAttendancePercent => AttendanceRules.shown.goal;

/// One point on a swimmer's attendance graph: one week (Monday to Sunday)
/// or one calendar month, and the marks in it.
class AttendancePeriod {
  AttendancePeriod(this.start, this.end) : summary = AttendanceSummary();
  final DateTime start;
  final DateTime end; // last day, inclusive
  final AttendanceSummary summary;

  /// Weeks: "24 Nov". Months: "Nov".
  String shortLabel(String period) => period == 'week'
      ? '${start.day} ${_months[start.month - 1]}'
      : _months[start.month - 1];

  /// Weeks: "Week of 24 Nov". Months: "November 2026".
  String longLabel(String period) => period == 'week'
      ? 'Week of ${start.day} ${_months[start.month - 1]}'
      : '${_monthNames[start.month - 1]} ${start.year}';
}

/// 1 -> "January".
String monthName(int month) => _monthNames[month - 1];

/// 1 -> "Jan".
String shortMonthName(int month) => _months[month - 1];

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Splits one swimmer's marks into weeks or months ([period] is 'week' or
/// 'month') from the start of the season to [today], oldest first. Weeks
/// start on Monday; the first starts with the season. Periods with no marks
/// are kept (their percent is null) so gaps show on the graph.
List<AttendancePeriod> attendanceByPeriod(
  Iterable<AttendanceRecord> marks,
  String period, [
  DateTime? today,
]) {
  final t = dateOnly(today);
  final seasonStart = SeasonRules.shown.start(t);
  final periods = <AttendancePeriod>[];
  var start = seasonStart;
  while (!start.isAfter(t)) {
    final DateTime next = period == 'week'
        ? DateTime(start.year, start.month, start.day + 8 - start.weekday)
        : DateTime(start.year, start.month + 1, 1);
    final last = DateTime(next.year, next.month, next.day - 1);
    periods.add(AttendancePeriod(start, last.isAfter(t) ? t : last));
    start = next;
  }
  for (final m in marks) {
    final d = dateOnly(m.date);
    for (final p in periods) {
      if (!d.isBefore(p.start) && !d.isAfter(p.end)) {
        p.summary.add(m.status, extra: m.isExtra);
        break;
      }
    }
  }
  return periods;
}

// ---------- Events ----------

/// The event types, in the order the form shows them.
const eventKinds = ['meet', 'social', 'other'];

/// "Meet", "Social", "Other".
String eventKindLabel(String kind) => switch (kind) {
  'meet' => 'Meet',
  'social' => 'Social',
  'other' => 'Other',
  _ => kind,
};

/// "LCM (50 m)" or "SCM (25 m)".
String courseLabel(String course) => switch (course) {
  'lcm' => 'LCM (50 m)',
  'scm' => 'SCM (25 m)',
  _ => course,
};

/// When an event is, for people: "Sat 13 Dec", "Sat 13 - Sun 14 Dec",
/// "Sat 13 Dec, 7:00 AM-6:00 PM" or across months "Wed 31 Dec - Thu 1 Jan".
String eventWhen(ClubEvent e) {
  final a = e.startDate;
  final b = e.endDate;
  String days;
  if (a == b) {
    days = formatDayShort(a);
  } else if (a.month == b.month && a.year == b.year) {
    days = '${weekdayShort(a.weekday)} ${a.day} - ${formatDayShort(b)}';
  } else {
    days = '${formatDayShort(a)} - ${formatDayShort(b)}';
  }
  if (e.allDay) return days;
  if (a == b) return '$days, ${timeRange(e.start!, e.end!)}';
  return '$days, from ${formatTime(e.start!)}';
}

/// True when the event was changed in the last 3 days, so families see
/// an "Updated" tag on it.
bool recentlyUpdated(ClubEvent e, {DateTime? now}) {
  final u = e.updatedAt;
  if (u == null) return false;
  return (now ?? DateTime.now()).difference(u) < const Duration(days: 3);
}

/// A Google Maps search link for a place, so families can get directions.
Uri mapsLink(String place) =>
    Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': place});

// ---------- Swim times and personal bests ----------

/// The courses, in the order the screens show them.
const courses = ['lcm', 'scm'];

/// "LCM 50 m" / "SCM 25 m" for the course toggles.
String courseShort(String course) => switch (course) {
  'lcm' => 'LCM 50 m',
  'scm' => 'SCM 25 m',
  _ => course,
};

/// The events a time can be entered for in [course], in the usual order:
/// Free 50 to 1500; Back, Breast and Fly 50 to 200; IM 100 (SCM only),
/// 200 and 400. The database checks the same list.
List<SwimEvent> swimEvents(String course) => [
  for (final d in const [50, 100, 200, 400, 800, 1500]) SwimEvent('free', d),
  for (final s in const ['back', 'breast', 'fly'])
    for (final d in const [50, 100, 200]) SwimEvent(s, d),
  if (course == 'scm') const SwimEvent('im', 100),
  const SwimEvent('im', 200),
  const SwimEvent('im', 400),
];

/// A time in hundredths for people: 2984 -> "29.84", 6542 -> "1:05.42",
/// 96233 -> "16:02.33".
String formatSwimTime(int cs) {
  final minutes = cs ~/ 6000;
  final seconds = (cs % 6000) ~/ 100;
  final hundredths = (cs % 100).toString().padLeft(2, '0');
  if (minutes == 0) return '$seconds.$hundredths';
  return '$minutes:${seconds.toString().padLeft(2, '0')}.$hundredths';
}

/// A difference between two times: "-0.68", "+1.20".
String formatTimeDiff(int cs) =>
    '${cs < 0 ? '-' : '+'}${formatSwimTime(cs.abs())}';

/// A time the coach typed, in hundredths, or null if it can't be read.
/// Takes "1:05.42", "65.42", "29.8" (tenths), "1:05" or "1.05.42".
int? parseSwimTime(String text) {
  var t = text.trim().replaceAll(',', '.').replaceAll(' ', '');
  var minutes = 0;
  // "1.05.42" means 1:05.42.
  if (!t.contains(':') && '.'.allMatches(t).length == 2) {
    t = t.replaceFirst('.', ':');
  }
  if (t.contains(':')) {
    final parts = t.split(':');
    if (parts.length != 2 || !RegExp(r'^\d{1,2}$').hasMatch(parts[0])) {
      return null;
    }
    minutes = int.parse(parts[0]);
    t = parts[1];
    if (!RegExp(r'^\d{2}(\.\d{1,2})?$').hasMatch(t)) return null;
  }
  final m = RegExp(r'^(\d{1,3})(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final seconds = int.parse(m.group(1)!);
  if (minutes > 0 && seconds >= 60) return null;
  final fraction = (m.group(2) ?? '0').padRight(2, '0');
  final cs = (minutes * 60 + seconds) * 100 + int.parse(fraction);
  return cs > 0 && cs < 360000 ? cs : null;
}

/// A time in hundredths as MM:SS.hh: 6542 -> "01:05.42".
String padSwimTime(int cs) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(cs ~/ 6000)}:${two(cs % 6000 ~/ 100)}.${two(cs % 100)}';
}

/// What was typed so far as MM:SS.hh, or null if it can't be a time.
/// With a dot or colon each part keeps its place: "32.2" -> "00:32.20",
/// "1:32" -> "01:32.00". Only digits fill in from the right, like a
/// stopwatch: "13220" -> "01:32.20".
String? typedSwimTime(String typed) {
  if (typed.isEmpty) return '';
  final m = RegExp(r'^(\d+)(?:([:.])(\d*)(?:[:.](\d*))?)?$')
      .firstMatch(typed.replaceAll(',', '.').replaceAll(';', ':'));
  if (m == null) return null;
  final first = m.group(1)!;
  final String minutes, seconds, hundredths;
  if (m.group(2) == null) {
    if (first.length > 6) return null;
    final d = first.padLeft(6, '0');
    minutes = d.substring(0, 2);
    seconds = d.substring(2, 4);
    hundredths = d.substring(4);
  } else if (m.group(2) == ':' || m.group(4) != null) {
    // "1:32.20", and "1.32.20" which means the same.
    minutes = first;
    seconds = m.group(3)!;
    hundredths = m.group(4) ?? '';
  } else {
    // "32.20", and "132.20" which means 1:32.20.
    if (first.length > 4) return null;
    final d = first.padLeft(4, '0');
    minutes = d.substring(0, 2);
    seconds = d.substring(2);
    hundredths = m.group(3)!;
  }
  if (minutes.length > 2 || seconds.length > 2 || hundredths.length > 2) {
    return null;
  }
  return '${minutes.padLeft(2, '0')}:${seconds.padLeft(2, '0')}'
      '.${hundredths.padRight(2, '0')}';
}

/// The fastest swim (earliest if tied) per event in [course]: the
/// swimmer's personal bests, in the usual event order.
List<SwimResult> personalBests(Iterable<SwimResult> results, String course) {
  final best = <SwimEvent, SwimResult>{};
  for (final r in results.where((r) => r.course == course)) {
    final b = best[r.event];
    if (b == null ||
        r.timeCs < b.timeCs ||
        (r.timeCs == b.timeCs && r.date.isBefore(b.date))) {
      best[r.event] = r;
    }
  }
  return [
    for (final e in swimEvents(course))
      if (best[e] != null) best[e]!,
  ];
}

/// One row of the personal bests table: the event with the LCM and SCM
/// best (null where there's no time). Only events with a time in either
/// course, in the usual event order.
List<(SwimEvent, SwimResult?, SwimResult?)> bestsTable(
  Iterable<SwimResult> results,
) {
  final lcm = {for (final r in personalBests(results, 'lcm')) r.event: r};
  final scm = {for (final r in personalBests(results, 'scm')) r.event: r};
  return [
    for (final e in swimEvents('scm'))
      if (lcm[e] != null || scm[e] != null) (e, lcm[e], scm[e]),
  ];
}

/// The best time (any event, LCM or SCM) set most recently, for the
/// "Latest best time" on the Home tab. Null without any times.
SwimResult? latestBest(Iterable<SwimResult> results) {
  SwimResult? latest;
  for (final c in const ['lcm', 'scm']) {
    for (final r in personalBests(results, c)) {
      if (latest == null || r.date.isAfter(latest.date)) latest = r;
    }
  }
  return latest;
}

/// Every swim in one event and course, fastest first.
List<SwimResult> swimsIn(
  Iterable<SwimResult> results,
  String course,
  SwimEvent event,
) =>
    results.where((r) => r.course == course && r.event == event).toList()
      ..sort((a, b) {
        final byTime = a.timeCs.compareTo(b.timeCs);
        return byTime != 0 ? byTime : a.date.compareTo(b.date);
      });

/// True when a PB was swum in the last 30 days, so it shows as NEW.
bool isNewPb(SwimResult r, {DateTime? today}) =>
    !dateOnly(r.date)
        .isBefore(dateOnly(today).subtract(const Duration(days: 30)));

/// True when someone is only a parent or swimmer in their clubs. Their
/// account details are then in Settings, not on the home screen.
bool onlyFamily(List<String?> roles) =>
    roles.isNotEmpty && roles.every((r) => r == 'parent' || r == 'swimmer');

/// The age groups the Team Rankings filter offers.
List<AgeGroup> get ageGroups => SeasonRules.shown.ageGroups;

/// One line of the Team Rankings.
class TeamBest {
  TeamBest(this.swimmer, this.best);
  final Swimmer swimmer;
  final SwimResult best;

  /// 1 for the fastest. Swimmers on the same time share a place and the
  /// next swimmer takes the next place: 1, 2, 2, 3.
  int place = 1;
}

/// Each swimmer's best in one event, fastest first. Only swimmers in
/// [swimmers] (already filtered by group, gender and age) are ranked.
List<TeamBest> teamRanking(
  Iterable<SwimResult> results,
  Iterable<Swimmer> swimmers,
) {
  final byId = {for (final s in swimmers) s.id: s};
  final best = <String, SwimResult>{};
  for (final r in results) {
    if (!byId.containsKey(r.swimmerId)) continue;
    final b = best[r.swimmerId];
    if (b == null ||
        r.timeCs < b.timeCs ||
        (r.timeCs == b.timeCs && r.date.isBefore(b.date))) {
      best[r.swimmerId] = r;
    }
  }
  final list = [for (final e in best.entries) TeamBest(byId[e.key]!, e.value)]
    ..sort((a, b) {
      final byTime = a.best.timeCs.compareTo(b.best.timeCs);
      if (byTime != 0) return byTime;
      final byDate = a.best.date.compareTo(b.best.date);
      return byDate != 0 ? byDate : compareSwimmers(a.swimmer, b.swimmer);
    });
  for (var i = 0; i < list.length; i++) {
    list[i].place = i > 0 && list[i].best.timeCs == list[i - 1].best.timeCs
        ? list[i - 1].place
        : (i == 0 ? 1 : list[i - 1].place + 1);
  }
  return list;
}

/// A coach's full name and the nickname they set, if any.
typedef CoachName = ({String name, String? nickname});

/// The nickname a coach typed, without extra spaces and without "Coach" in
/// front (the app adds that itself). Null when there is nothing left.
String? tidyCoachNickname(String? nickname) => tidyNickname(
  tidyNickname(nickname)
      ?.replaceFirst(RegExp(r'^coach(\s+|$)', caseSensitive: false), ''),
);

/// The coaches in charge of a group, written for people:
/// "Coach Miguel and Coach Jhazee", or "Coach Ana, Coach Ben and Coach Cy".
/// Uses each coach's nickname, or their first name when they have none; a
/// coach with no name at all shows as "Coach".
/// Empty when no coach is assigned.
String coachesInCharge(List<CoachName> coaches) {
  final names = [
    for (final c in coaches)
      c.nickname != null
          ? 'Coach ${c.nickname}'
          : c.name.trim().isEmpty
          ? 'Coach'
          : 'Coach ${c.name.trim().split(RegExp(r'\s+')).first}',
  ];
  return andList(names);
}

/// Names written for people: "Mia", "Mia and Leo", "Mia, Leo and Ana".
String andList(List<String> names) => names.length < 2
    ? names.join()
    : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// When a notification came, for people: "Just now", "5 min ago",
/// "3 h ago", "Yesterday", "4 days ago", then the date ("26 Nov 2026").
String timeAgo(DateTime when, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final diff = n.difference(when);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  final days = DateTime(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime(when.year, when.month, when.day)).inDays;
  if (days <= 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  return formatDate(when);
}

// ---------- Meet names ----------

/// Short names kept in capitals when a meet name is tidied.
const _meetAcronyms = {
  'AAF',
  'AB',
  'ABC',
  'BSM',
  'CAR',
  'FCAAF',
  'FINA',
  'ISM',
  'LC',
  'LCM',
  'NCAA',
  'NCR',
  'PAI',
  'PCA',
  'PH',
  'PSI',
  'SC',
  'SCM',
  'SCY',
  'UAAP',
  'UP',
  'UPVST',
  'USA',
  'II',
  'III',
  'IV',
  'VI',
  'VII',
  'VIII',
  'IX',
};
const _meetSmallWords = {'and', 'of', 'the', 'at', 'for', 'in', 'on', 'vs'};

/// Results files write meet names in different styles, some in ALL
/// CAPITALS. For showing them, a name written in capitals becomes
/// "Title Case", keeping short names like FCAAF or PAI in capitals.
/// Names already in mixed case are left as they are. Saved names don't
/// change.
String tidyMeetName(String name) {
  // Lower-case letters right after a number ("9th", "10ft") don't make
  // a name mixed case; only words that start with a letter count.
  final words = RegExp(r'(?<![0-9A-Za-z])[A-Za-z][A-Za-z0-9]*')
      .allMatches(name)
      .map((m) => m[0]!);
  if (!words.any((w) => w.contains(RegExp('[A-Z]'))) ||
      words.any((w) => w.contains(RegExp('[a-z]')))) {
    return name;
  }
  var first = true;
  return name.replaceAllMapped(RegExp(r'[A-Za-z0-9]+'), (m) {
    final w = m[0]!;
    final wasFirst = first;
    first = false;
    final letters = w.replaceAll(RegExp('[0-9]'), '');
    if (letters.isEmpty) return w; // a number, like 2026
    if (_meetAcronyms.contains(w) || _meetAcronyms.contains(letters)) return w;
    // Starts with a number: "10FT" becomes "10ft", "9TH" becomes "9th".
    if (RegExp('^[0-9]').hasMatch(w)) return w.toLowerCase();
    // A short word with no vowels is a short name: "LC", "BSM".
    if (w.length <= 5 && !RegExp('[AEIOUY]').hasMatch(letters)) return w;
    // Letters with a number: "R1" stays, "LEG3" becomes "Leg3".
    if (letters.length <= 2 && RegExp('^[A-Z]+[0-9]').hasMatch(w)) return w;
    final lower = w.toLowerCase();
    if (!wasFirst && _meetSmallWords.contains(lower)) return lower;
    return lower[0].toUpperCase() + lower.substring(1);
  });
}

// ---------- Hall of Fame ----------

/// The school Hall of Fame names people "Name (Club)". Splits that into
/// the name and the club; the club is '' when there are no brackets.
(String, String) splitClubName(String s) {
  final t = s.trim();
  final i = t.lastIndexOf(' (');
  if (!t.endsWith(')') || i <= 0) return (t, '');
  return (t.substring(0, i), t.substring(i + 2, t.length - 1));
}

/// The ages that have Hall of Fame records for [gender], youngest first.
List<int> recordAges(Iterable<TeamRecord> records, String gender) => {
  for (final r in records)
    if (r.gender == gender && r.age != null) r.age!,
}.toList()..sort();

/// The events that have Hall of Fame records, in the usual event order,
/// for the event picker: individual events, or relay events when [relays].
/// With a [course], only that course's events (no 100 IM in LCM).
List<String> hallOfFameEvents(
  Iterable<TeamRecord> records,
  Iterable<RelayRecord> relayRecords, {
  required bool relays,
  String? course,
}) {
  if (course != null) {
    records = records.where((r) => r.course == course);
    relayRecords = relayRecords.where((r) => r.course == course);
  }
  if (relays) {
    const strokeOrder = ['free', 'medley', 'back', 'breast', 'fly'];
    final list = relayRecords.toList()
      ..sort((a, b) {
        final byStroke = strokeOrder
            .indexOf(a.stroke)
            .compareTo(strokeOrder.indexOf(b.stroke));
        return byStroke != 0 ? byStroke : a.distance.compareTo(b.distance);
      });
    return {for (final r in list) r.label}.toList();
  }
  final have = {for (final r in records) r.event};
  return {
    // The SCM list has every event in order (100 IM before 200 IM).
    for (final e in swimEvents(course ?? 'scm'))
      if (have.contains(e)) e.label,
  }.toList();
}

/// The Hall of Fame for one list (course, gender, and an age or null for
/// all-time), grouped by event in the usual event order. Each event's
/// records are fastest first.
List<(SwimEvent, List<TeamRecord>)> recordsByEvent(
  Iterable<TeamRecord> records, {
  required String course,
  required String gender,
  int? age,
}) {
  final byEvent = <SwimEvent, List<TeamRecord>>{};
  for (final r in records) {
    if (r.course != course || r.gender != gender || r.age != age) continue;
    byEvent.putIfAbsent(r.event, () => []).add(r);
  }
  return [
    for (final e in swimEvents(course))
      if (byEvent[e] != null)
        (
          e,
          byEvent[e]!..sort((a, b) {
            final byPlace = a.place.compareTo(b.place);
            if (byPlace != 0) return byPlace;
            final byDate = a.date.compareTo(b.date);
            return byDate != 0
                ? byDate
                : a.swimmerName.compareTo(b.swimmerName);
          }),
        ),
  ];
}

/// The relay records for one course and gender, grouped by relay event
/// (Free relays first, then Medley, shortest first). Fastest first.
List<(String, List<RelayRecord>)> relaysByEvent(
  Iterable<RelayRecord> relays, {
  required String course,
  required String gender,
}) {
  const strokeOrder = ['free', 'medley', 'back', 'breast', 'fly'];
  final list =
      relays.where((r) => r.course == course && r.gender == gender).toList()
        ..sort((a, b) {
          final byStroke = strokeOrder
              .indexOf(a.stroke)
              .compareTo(strokeOrder.indexOf(b.stroke));
          if (byStroke != 0) return byStroke;
          final byDistance = a.distance.compareTo(b.distance);
          if (byDistance != 0) return byDistance;
          final byPlace = a.place.compareTo(b.place);
          return byPlace != 0 ? byPlace : a.date.compareTo(b.date);
        });
  final groups = <(String, List<RelayRecord>)>[];
  for (final r in list) {
    if (groups.isEmpty || groups.last.$1 != r.label) {
      groups.add((r.label, [r]));
    } else {
      groups.last.$2.add(r);
    }
  }
  return groups;
}

// ---------- Coaches' Team Dashboard ----------

/// The swimmers who take part in Team Rankings: not those whose group is
/// left out of rankings (e.g. Alumni / Masters). The Hall of Fame still
/// has everyone.
List<Swimmer> rankedSwimmers(
  Iterable<Swimmer> swimmers,
  Iterable<Group> groups,
) {
  final leftOut = {
    for (final g in groups)
      if (g.leftOutOfAttendance) g.id,
  };
  return [
    for (final s in swimmers)
      if (!leftOut.contains(s.currentGroupId)) s,
  ];
}

/// How many places the Records and rankings cards show. Hall of Fame gets
/// its places from the database (hall_of_fame_top5.sql).
const topPlaces = 5;

/// The [topPlaces] of Team Rankings for each event in [course], for the
/// dashboard's swipe cards: only swimmers of [gender], and of the age
/// group at [ageGroup] (an index into [ageGroups]; null = all ages) by
/// their age today. Events nobody has swum are left out.
List<(SwimEvent, List<TeamBest>)> teamBestsByEvent(
  Iterable<SwimResult> results,
  Iterable<Swimmer> swimmers, {
  required String course,
  required String gender,
  int? ageGroup,
  DateTime? today,
}) {
  final kept = swimmers.where((s) {
    if (s.gender != gender) return false;
    if (ageGroup == null) return true;
    final (_, from, to) = ageGroups[ageGroup];
    final age = ageOn(s.birthDate, today);
    return age >= from && (to == null || age <= to);
  }).toList();
  final byEvent = <SwimEvent, List<SwimResult>>{};
  for (final r in results) {
    if (r.course == course) byEvent.putIfAbsent(r.event, () => []).add(r);
  }
  return [
    for (final e in swimEvents(course))
      if (byEvent[e] != null)
        (
          e,
          teamRanking(
            byEvent[e]!,
            kept,
          ).where((t) => t.place <= topPlaces).toList(),
        ),
  ].where((p) => p.$2.isNotEmpty).toList();
}

/// Team Rankings for relays: the fastest relays that today's team swam,
/// for one course and gender, [topPlaces] per relay event. A relay
/// counts only when every leg is a swimmer in [swimmers] (see
/// [rankedSwimmers]), and each line-up of 4 shows once, at its best time.
/// Tied times share a place: 1, 2, 2, 3. Grouped like [relaysByEvent].
List<(String, List<RelayRecord>)> teamRelayRankings(
  Iterable<RelayRecord> relays,
  Iterable<Swimmer> swimmers, {
  required String course,
  required String gender,
  String? category, // '12U' or '13O'; null = every relay
}) {
  final byId = {for (final s in swimmers) s.id: s};
  // The best swim of each line-up, per relay event.
  final best = <String, RelayRecord>{};
  for (final r in relays) {
    if (r.course != course || r.gender != gender) continue;
    if (category != null && r.category != category) continue;
    if (r.swimmerIds.isEmpty ||
        r.swimmerIds.any((id) => !byId.containsKey(id))) {
      continue;
    }
    final key =
        '${r.stroke} ${r.distance} ${([...r.swimmerIds]..sort()).join(',')}';
    final b = best[key];
    if (b == null ||
        r.timeCs < b.timeCs ||
        (r.timeCs == b.timeCs && r.date.isBefore(b.date))) {
      best[key] = r;
    }
  }
  final byEvent = <String, List<RelayRecord>>{};
  for (final r in best.values) {
    byEvent.putIfAbsent('${r.stroke} ${r.distance}', () => []).add(r);
  }
  final ranked = <RelayRecord>[];
  for (final list in byEvent.values) {
    list.sort((a, b) {
      final byTime = a.timeCs.compareTo(b.timeCs);
      return byTime != 0 ? byTime : a.date.compareTo(b.date);
    });
    var place = 0;
    for (var i = 0; i < list.length; i++) {
      if (i == 0 || list[i].timeCs != list[i - 1].timeCs) place++;
      if (place > topPlaces) break;
      ranked.add(
        list[i].ranked(place, [
          for (final id in list[i].swimmerIds) byId[id]!.fullName,
        ]),
      );
    }
  }
  return relaysByEvent(ranked, course: course, gender: gender);
}

/// The next [count] training sessions after today (not cancelled),
/// soonest first.
List<SessionOverview> upcomingSessions(
  Iterable<SessionOverview> sessions, {
  int count = 2,
  DateTime? today,
}) {
  final day = dateOnly(today);
  return (sessions
          .where((s) => !s.cancelled && dateOnly(s.date).isAfter(day))
          .toList()
        ..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          return byDate != 0 ? byDate : a.start.compareTo(b.start);
        }))
      .take(count)
      .toList();
}

/// Sessions that still need attendance, grouped by training group (highest
/// group first, then by name). Each group's sessions are newest first.
List<(String, List<SessionOverview>)> needsAttendanceByGroup(
  Iterable<SessionOverview> sessions, {
  DateTime? now,
}) {
  final byGroup = <String, List<SessionOverview>>{};
  for (final s in needsAttendance(sessions, now: now)) {
    byGroup.putIfAbsent(s.groupId, () => []).add(s);
  }
  final groups = byGroup.values.toList()
    ..sort((a, b) {
      final byLevel = b.first.groupLevel.compareTo(a.first.groupLevel);
      return byLevel != 0
          ? byLevel
          : a.first.groupName.compareTo(b.first.groupName);
    });
  return [for (final g in groups) (g.first.groupName, g)];
}

/// The sessions a coach can jump to from the take-attendance screen,
/// grouped by training group (highest group first, then by name). Each
/// group shows its sessions on the same day as [current], plus any session
/// still needing attendance. Newest day first, morning first within a day.
/// Cancelled sessions are left out. Groups with nothing to show are left out.
List<(String, List<SessionOverview>)> switchGroupChoices(
  Iterable<SessionOverview> sessions,
  SessionOverview current, {
  DateTime? now,
}) {
  final day = dateOnly(current.date);
  final needIds = {
    for (final s in needsAttendance(sessions, now: now)) s.sessionId,
  };
  final byGroup = <String, List<SessionOverview>>{};
  for (final s in sessions) {
    if (s.cancelled) continue;
    if (dateOnly(s.date) != day && !needIds.contains(s.sessionId)) continue;
    byGroup.putIfAbsent(s.groupId, () => []).add(s);
  }
  final groups = byGroup.values.toList()
    ..sort((a, b) {
      final byLevel = b.first.groupLevel.compareTo(a.first.groupLevel);
      return byLevel != 0
          ? byLevel
          : a.first.groupName.compareTo(b.first.groupName);
    });
  // Days counted back from today, so newer days sort first.
  int daysAgo(SessionOverview s) =>
      dateOnly(now).difference(dateOnly(s.date)).inDays;
  for (final g in groups) {
    g.sort(byDayThenStart(daysAgo, (s) => s.start));
  }
  return [for (final g in groups) (g.first.groupName, g)];
}

/// The sessions a coach can add to the take-attendance screen to mark
/// several groups on one page: other groups' sessions on the same day as
/// the first one, not cancelled and not already on the page. Grouped by
/// training group (highest group first, then by name), morning first.
List<(String, List<SessionOverview>)> addGroupChoices(
  Iterable<SessionOverview> sessions,
  List<SessionOverview> onPage,
) {
  if (onPage.isEmpty) return [];
  final day = dateOnly(onPage.first.date);
  final pageIds = {for (final s in onPage) s.sessionId};
  final byGroup = <String, List<SessionOverview>>{};
  for (final s in sessions) {
    if (s.cancelled || pageIds.contains(s.sessionId)) continue;
    if (dateOnly(s.date) != day) continue;
    byGroup.putIfAbsent(s.groupId, () => []).add(s);
  }
  final groups = byGroup.values.toList()
    ..sort((a, b) {
      final byLevel = b.first.groupLevel.compareTo(a.first.groupLevel);
      return byLevel != 0
          ? byLevel
          : a.first.groupName.compareTo(b.first.groupName);
    });
  for (final g in groups) {
    g.sort((a, b) => a.start.compareTo(b.start));
  }
  return [for (final g in groups) (g.first.groupName, g)];
}

/// The short tag shown beside each swimmer when several groups are on the
/// take-attendance page: the group name, plus the start time when the same
/// group has two sessions on the page (e.g. "Gold 6:00 AM").
String sessionTag(SessionOverview s, List<SessionOverview> onPage) {
  final twice = onPage.where((o) => o.groupId == s.groupId).length > 1;
  return twice ? '${s.groupName} ${formatTime(s.start)}' : s.groupName;
}

// ---------- Season leaderboards ----------------------------------------

/// "92.5%" (no ".0" for whole numbers: "100%").
String formatPercent(double p) =>
    p == p.roundToDouble() ? '${p.round()}%' : '${p.toStringAsFixed(1)}%';

/// "12.34 pts" / "1 pt".
String formatPoints(double p) {
  final text = p == p.roundToDouble() ? '${p.round()}' : p.toStringAsFixed(2);
  return '$text ${p == 1 ? 'pt' : 'pts'}';
}

/// "On time 37 of 40" (extra sessions are half: "On time 37.5 of 40.5").
String attendanceBoardLine(LeaderboardRow r) =>
    'On time ${halfCount(r.onTime)} of ${halfCount(r.counted)}';

/// "3 meets · 5 faster swims".
String improvementBoardLine(LeaderboardRow r) =>
    '${r.meets} ${r.meets == 1 ? 'meet' : 'meets'} · '
    '${r.improvedSwims} faster ${r.improvedSwims == 1 ? 'swim' : 'swims'}';

// ---------- A swimmer's own improvement points --------------------------

/// One swim that earned improvement points: its seed (entry) time, the
/// time swum and the points, in hundredths of a point (120 = 1.20 pts).
class ImprovedSwim {
  const ImprovedSwim({
    required this.event,
    required this.course,
    required this.meetName,
    required this.date,
    required this.seedCs,
    required this.timeCs,
    required this.pointsX100,
  });
  final SwimEvent event;
  final String course;
  final String meetName;
  final DateTime date;
  final int seedCs;
  final int timeCs;
  final int pointsX100;

  double get points => pointsX100 / 100;
}

/// A swimmer's improvement this season: the total and the swims that
/// earned points, best first (most points, then most recent).
class SeasonImprovement {
  SeasonImprovement(
    List<ImprovedSwim> swims, {
    this.rule = ImprovementRule.standard,
  }) : swims = [...swims.where((s) => s.pointsX100 > 0)]
         ..sort((a, b) {
           final byPoints = b.pointsX100.compareTo(a.pointsX100);
           return byPoints != 0 ? byPoints : b.date.compareTo(a.date);
         });

  /// How the club counts the points.
  final ImprovementRule rule;

  /// Only the swims that earned points, best first.
  final List<ImprovedSwim> swims;

  double get total => swims.fold(0, (sum, s) => sum + s.pointsX100) / 100;

  /// The [n] swims with the most points.
  List<ImprovedSwim> top([int n = 3]) => swims.take(n).toList();
}
