import 'logic.dart';
import 'models.dart';

/// How big a swimmer's fire is.
enum FireLevel {
  none(0, ''),

  /// What is left of a fire that just went out ([Streak.warm]).
  embers(0, 'Embers'),
  onFire(3, 'On fire'),
  blazing(10, 'Blazing'),
  blue(20, 'Blue flame');

  const FireLevel(this.days, this.title);

  /// The streak it starts at.
  final int days;
  final String title;

  static FireLevel of(int days) =>
      values.lastWhere((l) => l != embers && days >= l.days);

  /// The level after this one, if there is one.
  FireLevel? get next => switch (this) {
    none || embers => onFire,
    onFire => blazing,
    blazing => blue,
    blue => null,
  };
}

/// How a streak counts, in words.
const streakRule =
    'Each training day you come to on time adds one day. A meet counts too.\n\n'
    'Late and Early-Up days don\'t add a day, but they keep the streak going. '
    'Absent, Excused and Did not finish end it.\n\n'
    'Days with no training don\'t matter, and neither does an extra session '
    'you skip.\n\n'
    '3 days: on fire\n10 days: blazing\n20 days: blue flame\n\n'
    'When a streak ends, the fire burns down to embers. Come on time to the '
    'next training and it lights again. After $embersLast missed days the '
    'embers are cold, and it takes 3 days in a row again.';

/// The first day to read marks from for a streak: a year back, the most the
/// database gives at once.
DateTime streakFrom(DateTime today) =>
    DateTime(today.year, today.month, today.day - 365);

/// A swimmer's training streak.
class Streak {
  const Streak({this.days = 0, this.best = 0, this.warm = false});

  /// Training days in a row on time, up to now.
  final int days;

  /// The longest streak of the last year, this one included.
  final int best;

  /// A fire went out not long ago: fewer than [embersLast] missed training
  /// days since. One day on time lights it again.
  final bool warm;

  FireLevel get level {
    final level = FireLevel.of(days);
    if (level != FireLevel.none || !warm) return level;
    return days == 0 ? FireLevel.embers : FireLevel.onFire;
  }
}

/// The missed training day on which the embers are cold.
const embersLast = 3;

/// The streak from [marks], up to the newest of them. Miguel's rule: Late
/// and Early-Up don't add a day but don't end the streak; any other missed
/// mark ends it. A day with more than one session adds one day, and only
/// when all of it was on time.
Streak attendanceStreak(Iterable<AttendanceRecord> marks) {
  final byDay = <DateTime, List<String>>{};
  for (final m in marks) {
    // Extra sessions are optional, so not coming is not a missed day.
    if (m.isExtra && (m.status == 'absent' || m.status == 'excused')) continue;
    (byDay[dateOnly(m.date)] ??= []).add(m.status);
  }
  const onTime = {'present', 'competition'};
  const keeps = {'present', 'competition', 'late', 'early_up'};
  var days = 0;
  var best = 0;
  // Missed days since the last fire; null while there has been none.
  int? missed;
  for (final day in byDay.keys.toList()..sort()) {
    final statuses = byDay[day]!;
    if (!statuses.every(keeps.contains)) {
      days = 0;
      if (missed != null) missed++;
    } else if (statuses.every(onTime.contains)) {
      days++;
      if (days > best) best = days;
      if (days >= FireLevel.onFire.days) missed = 0;
    }
  }
  return Streak(
    days: days,
    best: best,
    warm: missed != null && missed < embersLast,
  );
}

/// "1 day in a row", "12 days in a row".
String streakText(int streak) =>
    '$streak ${streak == 1 ? 'day' : 'days'} in a row';

/// What to do for a bigger fire: "7 more to be blazing". Null at the top.
String? nextFireText(Streak streak) {
  final next = streak.level.next;
  if (next == null) return null;
  final more = next.days - streak.days;
  return switch (next) {
    FireLevel.blazing => '$more more to be blazing',
    FireLevel.blue => '$more more for a blue flame',
    _ => '$more more to catch fire',
  };
}
