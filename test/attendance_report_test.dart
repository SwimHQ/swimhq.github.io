import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/attendance_report.dart';

ReportMark mark(
  String id,
  int month,
  int day,
  String status, {
  String? venue = 'DBM',
  String? group = 'g1',
  String? session,
  bool extra = false,
}) => ReportMark(
  swimmerId: id,
  firstName: 'First$id',
  lastName: 'Last$id',
  date: DateTime(2026, month, day),
  status: status,
  venue: venue,
  groupId: group,
  sessionId: session ?? '$group-$month-$day',
  isExtra: extra,
);

void main() {
  test('sessions, venues, late, early-up and ranks', () {
    final page = buildReportPage('August 2026', [
      mark('a', 8, 1, 'present'),
      mark('a', 8, 2, 'late', venue: 'Pool B'),
      mark('a', 8, 3, 'early_up'),
      mark('b', 8, 1, 'present'),
      mark('b', 8, 2, 'competition', venue: null),
      mark('b', 8, 3, 'absent'),
      mark('c', 8, 1, 'present'),
      mark('c', 8, 2, 'absent'),
      mark('c', 8, 3, 'excused'), // left out of c's total
      mark('d', 8, 1, 'absent'), // never came: not listed
    ], minToRank: 1);
    expect(page.sessions, 3);
    expect(page.venues, ['DBM', 'Pool B', 'Other']); // Other always last
    expect(page.rows.map((r) => r.name), [
      'Lasta, Firsta',
      'Lastb, Firstb',
      'Lastc, Firstc',
    ]);
    final a = page.rows[0];
    expect((a.rank, a.attended, a.outOf, a.percent), (1, 3, 3, 100));
    expect((a.late, a.earlyUp), (1, 1));
    expect(a.byVenue, [2, 1, 0]);
    final b = page.rows[1];
    expect((b.attended, b.outOf), (2, 3));
    expect(b.byVenue, [1, 0, 1]);
    final c = page.rows[2];
    expect((c.attended, c.outOf, c.percent), (1, 2, 50));
    expect(page.rows.map((r) => r.rank), [1, 2, 3]);
  });

  test('extra sessions: half if they come, not counted if they miss it', () {
    final page = buildReportPage('x', [
      for (final d in [1, 2, 3]) mark('a', 8, d, 'present'),
      mark('a', 8, 4, 'absent'),
      mark('a', 8, 5, 'late', extra: true),
      for (final d in [1, 2, 3]) mark('b', 8, d, 'present'),
      mark('b', 8, 4, 'absent'),
      mark('b', 8, 5, 'absent', extra: true),
    ], minToRank: 1);
    expect(page.rows.map((r) => r.total), ['3.5/4.5', '3/4']);
    expect(page.rows.map((r) => r.percent), [78, 75]);
    expect(page.rows.first.late, 1);
  });

  test('a session is extra only between the days it was for some', () {
    final w = {'selected_from': '2026-12-01', 'selected_until': '2026-12-10'};
    expect(isExtraDay('2026-11-30', w), isFalse);
    expect(isExtraDay('2026-12-01', w), isTrue);
    expect(isExtraDay('2026-12-10', w), isTrue);
    expect(isExtraDay('2026-12-11', w), isFalse);
    expect(isExtraDay('2026-12-11', {...w, 'selected_until': null}), isTrue);
    expect(isExtraDay('2026-12-11', null), isFalse);
  });

  test('two sessions in one day count as two', () {
    final page = buildReportPage('x', [
      mark('a', 8, 1, 'present', session: 'am'),
      mark('a', 8, 1, 'late', venue: 'Gym', session: 'pm'),
      mark('b', 8, 1, 'present', session: 'am'),
      mark('b', 8, 1, 'absent', session: 'pm'),
    ], minToRank: 1);
    expect(page.sessions, 2);
    expect(page.rows[0].attended, 2);
    expect(page.rows[0].byVenue, [1, 1]);
    expect(page.rows[1].attended, 1);
    expect(page.rows[1].outOf, 2);
  });

  test(
    'same attendance shares a rank and the next rank skips (1, 2, 2, 4)',
    () {
      final page = buildReportPage('x', [
        for (final d in [1, 2, 3]) mark('a', 8, d, 'present'),
        for (final d in [1, 2]) mark('b', 8, d, 'present'),
        mark('b', 8, 3, 'absent'),
        for (final d in [1, 2]) mark('c', 8, d, 'present'),
        mark('c', 8, 3, 'absent'),
        mark('d', 8, 1, 'present'),
        for (final d in [2, 3]) mark('d', 8, d, 'absent'),
      ], minToRank: 1);
      expect(page.rows.map((r) => r.rank), [1, 2, 2, 4]);
    },
  );

  test('a group that trains less is not marked down', () {
    final page = buildReportPage('x', [
      for (final d in [1, 2, 3, 4]) mark('a', 8, d, 'present', group: 'g1'),
      for (final d in [1, 2]) mark('b', 8, d, 'present', group: 'g2'),
    ], minToRank: 1);
    expect(page.rows.map((r) => r.percent), [100, 100]);
    expect(page.rows.map((r) => r.rank), [1, 1]);
  });

  test('one recorded session (1/1) is not ranked first at 100%', () {
    final page = buildReportPage('x', [
      for (final d in [1, 2, 3, 4, 5, 6]) mark('a', 8, d, 'present'),
      for (final d in [1, 2, 3, 4, 5]) mark('b', 8, d, 'present'),
      mark('b', 8, 6, 'absent'),
      for (final d in [1, 2, 3, 4]) mark('c', 8, d, 'present'),
      for (final d in [5, 6]) mark('c', 8, d, 'absent'),
      mark('z', 8, 1, 'late'),
    ]);
    expect(page.rows.map((r) => r.name).toList(), [
      'Lasta, Firsta',
      'Lastb, Firstb',
      'Lastc, Firstc',
      'Lastz, Firstz',
    ]);
    expect(page.rows.map((r) => r.rankLabel), ['1', '2', '3', '-']);
    final z = page.rows.last;
    expect((z.attended, z.outOf, z.ranked), (1, 1, false));
  });

  test('swimmers who missed part of a long report are still ranked', () {
    expect(minSessionsToRank([23, 23, 22, 1]), 5);
    expect(minSessionsToRank([165, 165, 165, 100, 76, 12]), 16);
    final page = buildReportPage('x', [
      for (var d = 1; d <= 20; d++) mark('a', 8, d, 'present'),
      for (var d = 1; d <= 8; d++) mark('b', 8, d, 'present'),
      for (var d = 1; d <= 4; d++) mark('c', 8, d, 'present'),
    ]);
    expect(page.rows.map((r) => r.rankLabel), ['1', '1', '-']);
  });

  test('a page per month with marks, then Overall', () {
    final report = AttendanceReport(
      teamName: 'DBM Swim Team',
      from: DateTime(2026, 8),
      to: DateTime(2026, 10),
      marks: [
        mark('a', 8, 1, 'present'),
        mark('a', 10, 1, 'present'),
        mark('a', 10, 2, 'absent'),
        mark('b', 10, 2, 'present'),
      ],
    );
    expect(report.pages.map((p) => p.title), [
      'August 2026',
      'October 2026',
      'Overall: August - October 2026',
    ]);
    expect(report.pages.last.sessions, 3);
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
