import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/attendance_report.dart';

ReportMark mark(
  String id,
  int month,
  int day,
  String status, {
  String? venue = 'DBM',
  String? group = 'g1',
}) => ReportMark(
  swimmerId: id,
  firstName: 'First$id',
  lastName: 'Last$id',
  date: DateTime(2026, month, day),
  status: status,
  venue: venue,
  groupId: group,
);

void main() {
  test('training days, venues, late, early-up and shared ranks', () {
    final page = buildReportPage('August 2026', [
      mark('a', 8, 1, 'present'),
      mark('a', 8, 2, 'late', venue: 'Pool B'),
      mark('a', 8, 3, 'early_up'),
      mark('b', 8, 1, 'present'),
      mark('b', 8, 2, 'competition', venue: null),
      mark('b', 8, 3, 'absent'),
      mark('c', 8, 1, 'present'),
      mark('c', 8, 2, 'absent'),
      mark('c', 8, 3, 'excused'),
      mark('d', 8, 1, 'absent'), // never came: not listed
    ]);
    expect(page.trainingDays, 3);
    expect(page.venues, ['DBM', 'Pool B', 'Other']); // Other always last
    expect(page.rows.map((r) => r.name), [
      'Lasta, Firsta',
      'Lastb, Firstb',
      'Lastc, Firstc',
    ]);
    final a = page.rows[0];
    expect((a.rank, a.days, a.percent, a.late, a.earlyUp), (1, 3, 100, 1, 1));
    expect(a.byVenue, [2, 1, 0]);
    expect(page.rows[1].rank, 2);
    expect(page.rows[1].byVenue, [1, 0, 1]);
    expect(page.rows[2].rank, 3);
    expect(page.rows[2].percent, 33);
  });

  test('equal days share a rank and the next rank skips (1, 2, 2, 4)', () {
    final page = buildReportPage('x', [
      for (final d in [1, 2, 3]) mark('a', 8, d, 'present'),
      for (final d in [1, 2]) mark('b', 8, d, 'present'),
      for (final d in [1, 2]) mark('c', 8, d, 'present'),
      mark('d', 8, 1, 'present'),
    ]);
    expect(page.rows.map((r) => r.rank), [1, 2, 2, 4]);
  });

  test('two sessions on one day count as one training day', () {
    final page = buildReportPage('x', [
      mark('a', 8, 1, 'present'),
      mark('a', 8, 1, 'late', venue: 'Gym'),
    ]);
    expect(page.trainingDays, 1);
    expect(page.rows.single.days, 1);
    expect(page.rows.single.late, 1);
    expect(page.rows.single.byVenue.reduce((x, y) => x + y), 1);
  });

  test('a page per month with marks, then Overall', () {
    final report = AttendanceReport(
      teamName: 'DBM Swim Team',
      from: DateTime(2026, 8),
      to: DateTime(2026, 10),
      marks: [
        mark('a', 8, 1, 'present'),
        mark('a', 10, 1, 'present'),
        mark('b', 10, 2, 'present'),
      ],
    );
    expect(report.pages.map((p) => p.title), [
      'August 2026',
      'October 2026',
      'Overall: August - October 2026',
    ]);
    expect(report.pages.last.trainingDays, 3);
    expect(report.toHtml(), contains('DBM Swim Team Attendance Report'));
    expect(report.toCsv(), contains(' 2/3'));
  });

  test('month range labels', () {
    expect(
      monthRangeLabel(DateTime(2026, 8), DateTime(2026, 8)),
      'August 2026',
    );
    expect(
      monthRangeLabel(DateTime(2026, 11), DateTime(2027, 1)),
      'November 2026 - January 2027',
    );
  });
}
