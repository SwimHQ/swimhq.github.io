import 'logic.dart';
import 'models.dart';

/// How big a swimmer's fire is.
enum FireLevel {
  none(0, ''),
  onFire(3, 'On fire'),
  blazing(10, 'Blazing'),
  blue(20, 'Blue flame');

  const FireLevel(this.days, this.title);

  /// The streak it starts at.
  final int days;
  final String title;

  static FireLevel of(int streak) => values.lastWhere((l) => streak >= l.days);

  /// The level after this one, if there is one.
  FireLevel? get next => index + 1 < values.length ? values[index + 1] : null;
}

/// How a streak counts, in words.
const streakRule =
    'Each training day you come to on time adds one day. A meet counts too.\n\n'
    'Late and Early-Up days don\'t add a day, but they keep the streak going. '
    'Absent, Excused and Did not finish end it.\n\n'
    'Days with no training don\'t matter, and neither does an extra session '
    'you skip.\n\n'
    '3 days: on fire\n10 days: blazing\n20 days: blue flame';

/// The first day to read marks from for a streak: a year back, the most the
/// database gives at once.
DateTime streakFrom(DateTime today) =>
    DateTime(today.year, today.month, today.day - 365);

/// How many training days in a row the swimmer has come on time, up to the
/// newest of [marks]. Miguel's rule: Late and Early-Up don't add a day but
/// don't end the streak; any other missed mark ends it. A day with more
/// than one session adds one day, and only when all of it was on time.
int attendanceStreak(Iterable<AttendanceRecord> marks) {
  final days = <DateTime, List<String>>{};
  for (final m in marks) {
    // Extra sessions are optional, so not coming is not a missed day.
    if (m.isExtra && (m.status == 'absent' || m.status == 'excused')) continue;
    (days[dateOnly(m.date)] ??= []).add(m.status);
  }
  const onTime = {'present', 'competition'};
  const keeps = {'present', 'competition', 'late', 'early_up'};
  var streak = 0;
  final newestFirst = days.keys.toList()..sort((a, b) => b.compareTo(a));
  for (final day in newestFirst) {
    final statuses = days[day]!;
    if (!statuses.every(keeps.contains)) break;
    if (statuses.every(onTime.contains)) streak++;
  }
  return streak;
}

/// "1 day in a row", "12 days in a row".
String streakText(int streak) =>
    '$streak ${streak == 1 ? 'day' : 'days'} in a row';

/// What to do for a bigger fire: "7 more to be blazing". Null at the top.
String? nextFireText(int streak) {
  final next = FireLevel.of(streak).next;
  if (next == null) return null;
  final more = next.days - streak;
  return switch (next) {
    FireLevel.blazing => '$more more to be blazing',
    FireLevel.blue => '$more more for a blue flame',
    _ => '$more more to catch fire',
  };
}
