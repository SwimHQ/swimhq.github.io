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

  AttendanceRecord mark(String sessionId, DateTime date, String status) =>
      AttendanceRecord(
        sessionId: sessionId,
        date: date,
        start: 16 * 60,
        end: 18 * 60,
        groupName: 'Juniors 2',
        status: status,
      );

  ScheduleEntry session(
    String id,
    DateTime date, {
    String status = 'scheduled',
  }) => ScheduleEntry(
    date: date,
    groupId: 'g',
    groupName: 'Juniors 2',
    status: status,
    sessionId: id,
    start: 16 * 60,
    end: 18 * 60,
  );

  test('weekStart is the Monday of the week', () {
    expect(weekStart(DateTime(2026, 12, 18, 9)), DateTime(2026, 12, 14));
    expect(weekStart(DateTime(2026, 12, 14)), DateTime(2026, 12, 14));
    expect(weekStart(DateTime(2026, 12, 20)), DateTime(2026, 12, 14));
  });

  test('weekAttendance counts this week out of its sessions', () {
    final week = [
      for (var i = 0; i < 6; i++) session('s$i', DateTime(2026, 12, 14 + i)),
      session('rest', DateTime(2026, 12, 20), status: 'rest'),
    ];
    expect(weekAttendance(week, []), '0/6');
    expect(
      weekAttendance(week, [
        mark('s0', DateTime(2026, 12, 14), 'present'),
        mark('s1', DateTime(2026, 12, 15), 'competition'),
        mark('s2', DateTime(2026, 12, 16), 'absent'),
      ]),
      '2/6',
    );
    // Half marks show as .5; Excused and cancelled are left out.
    final withCancel = [...week]
      ..[5] = session('s5', DateTime(2026, 12, 19), status: 'cancelled');
    expect(
      weekAttendance(withCancel, [
        mark('s0', DateTime(2026, 12, 14), 'present'),
        mark('s1', DateTime(2026, 12, 15), 'late'),
        mark('s2', DateTime(2026, 12, 16), 'excused'),
      ]),
      '1.5/4',
    );
  });

  test('weekAttendance: extra sessions add half, only when they come', () {
    final day = DateTime(2026, 12, 14);
    final week = [
      for (var i = 0; i < 3; i++) session('s$i', day),
      ScheduleEntry(
        date: day,
        groupId: 'g',
        groupName: 'Juniors 2',
        status: 'scheduled',
        sessionId: 'am',
        start: 5 * 60,
        end: 6 * 60,
        isExtra: true,
      ),
    ];
    expect(weekAttendance(week, []), '0/3');
    expect(
      weekAttendance(week, [
        mark('s0', day, 'present'),
        AttendanceRecord.fromRow({
          'session_id': 'am',
          'session_date': '2026-12-14',
          'start_time': '05:00:00',
          'end_time': '06:00:00',
          'status': 'present',
          'is_extra': true,
        }),
      ]),
      '1.5/3.5',
    );
  });

  test('swimmers and parents in one club open it straight away', () {
    expect(opensStraightToClub(['swimmer']), isTrue);
    expect(opensStraightToClub(['parent']), isTrue);
    expect(opensStraightToClub(['coach']), isFalse);
    expect(opensStraightToClub(['parent', 'parent']), isFalse);
    expect(opensStraightToClub([]), isFalse);
  });
}
