import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/month_copy.dart';

TrainingSession session(
  String id,
  DateTime date, {
  int start = 990,
  int end = 1140,
  String? label = 'PM Swim',
  String? notes,
  String? line = 'tue',
  bool cancelled = false,
}) => TrainingSession(
  id: id,
  groupId: 'g',
  date: date,
  start: start,
  end: end,
  label: label,
  notes: notes,
  weeklySessionId: line,
  oneOff: line == null,
  cancelled: cancelled,
);

void main() {
  final tuesday = WeeklySession(
    id: 'tue',
    weekday: 2,
    start: 990,
    end: 1140,
    startsOn: DateTime(2026, 1, 1),
    label: 'PM Swim',
  );

  test('nthWeekdayOf and matchingDay keep the week of the month', () {
    expect(
      nthWeekdayOf(DateTime(2026, 12), DateTime.tuesday, 0),
      DateTime(2026, 12, 1),
    );
    expect(nthWeekdayOf(DateTime(2026, 12), DateTime.monday, 4), isNull);
    // 2nd Tuesday of November (10th) -> 2nd Tuesday of December (8th).
    expect(
      matchingDay(DateTime(2026, 11, 10), DateTime(2026, 12)),
      DateTime(2026, 12, 8),
    );
    expect(addMonths(DateTime(2026, 12), 1), DateTime(2027, 1));
  });

  test('copies one-offs and single-day changes, not plain weekly days', () {
    final items = planMonthCopy(
      targetMonth: DateTime(2026, 12),
      today: DateTime(2026, 12, 4),
      weekly: [tuesday],
      restDays: [],
      source: [
        session('plain', DateTime(2026, 11, 10)), // unchanged weekly day
        session('edit', DateTime(2026, 11, 17), start: 1020, notes: 'Kick'),
        session(
          'one',
          DateTime(2026, 11, 14),
          start: 360,
          end: 480,
          label: 'Long swim',
          line: null,
        ),
        session(
          'gone',
          DateTime(2026, 11, 21),
          start: 360,
          line: null,
          cancelled: true,
        ),
        session('past', DateTime(2026, 11, 3), start: 1020), // -> Dec 1, past
      ],
      target: [
        session('t1', DateTime(2026, 12, 8)),
        session('t2', DateTime(2026, 12, 15)),
      ],
    );
    expect(items.length, 2);
    final one = items.firstWhere((i) => i.isNew);
    expect(one.date, DateTime(2026, 12, 12)); // 2nd Saturday
    final edit = items.firstWhere((i) => !i.isNew);
    expect(edit.targetId, 't2'); // 3rd Tuesday
    expect(edit.from.notes, 'Kick');
  });

  test('skips rest days and days that already match', () {
    final items = planMonthCopy(
      targetMonth: DateTime(2026, 12),
      today: DateTime(2026, 12, 1),
      weekly: [tuesday],
      restDays: [
        RestDay(
          id: 'r',
          startDate: DateTime(2026, 12, 12),
          endDate: DateTime(2026, 12, 12),
          isBreak: false,
        ),
      ],
      source: [
        session('one', DateTime(2026, 11, 14), start: 360, line: null),
        session('edit', DateTime(2026, 11, 17), start: 1020),
      ],
      target: [session('t2', DateTime(2026, 12, 15), start: 1020)],
    );
    expect(items, isEmpty);
  });
}
