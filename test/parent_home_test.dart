import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

ScheduleEntry entry(
  DateTime date,
  int start,
  int end, {
  String status = 'scheduled',
}) => ScheduleEntry(
  date: date,
  groupId: 'g',
  groupName: 'Juniors 2',
  status: status,
  sessionId: 's',
  start: start,
  end: end,
);

void main() {
  test('attendedLine counts half marks and leaves out Excused', () {
    final s = AttendanceSummary([
      'present',
      'present',
      'competition',
      'late',
      'absent',
      'excused',
    ]);
    expect(attendedLine(s), '3.5 / 5 training days attended');
    expect(s.percent, 70);
    expect(
      attendedLine(AttendanceSummary(['present'])),
      '1 / 1 training day attended',
    );
  });

  test('nextSession skips finished, rest and cancelled sessions', () {
    final today = DateTime(2026, 11, 29);
    final now = DateTime(2026, 11, 29, 18, 0);
    final entries = [
      entry(today, 6 * 60, 7 * 60), // this morning, done
      entry(today, 19 * 60, 20 * 60, status: 'cancelled'),
      entry(DateTime(2026, 11, 30), 16 * 60 + 30, 19 * 60),
    ];
    expect(nextSession(entries, now)?.date, DateTime(2026, 11, 30));
    expect(nextSession(entries.take(2).toList(), now), isNull);
  });
}
