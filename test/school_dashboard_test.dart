import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/screens/school_dashboard_screen.dart';

ClubStats _club(
  String name, {
  int marks = 0,
  double? pct,
  int pbs = 0,
  double? drop,
  int swimmers = 0,
}) => ClubStats(
  clubId: name,
  clubName: name,
  clubStatus: 'approved',
  swimmers: swimmers,
  groups: 1,
  coaches: 1,
  sessions: 2,
  marks: marks,
  attendancePct: pct,
  pbSwims: pbs,
  pbSwimmers: pbs,
  avgDropPct: drop,
);

void main() {
  test('totals add up and weight attendance by marks', () {
    final t = schoolTotals([
      _club('A', marks: 30, pct: 90, swimmers: 10, pbs: 1, drop: 2),
      _club('B', marks: 10, pct: 50, swimmers: 5, pbs: 3, drop: 4),
    ]);
    expect(t.swimmers, 15);
    expect(t.attendancePct, closeTo(80, 0.001));
    expect(t.avgDropPct, closeTo(3.5, 0.001));
  });

  test('clubs with no marks don\'t pull attendance down', () {
    final t = schoolTotals([_club('A', marks: 10, pct: 70), _club('B')]);
    expect(t.attendancePct, closeTo(70, 0.001));
  });

  test('date ranges', () {
    final today = DateTime(2026, 12, 1);
    expect(rangeDates(DashboardRange.last30, today).$1, DateTime(2026, 11, 2));
    expect(
      rangeDates(DashboardRange.thisSeason, today).$1,
      DateTime(2026, 1, 1),
    );
    expect(
      rangeDates(DashboardRange.lastSeason, today).$2,
      DateTime(2025, 12, 31),
    );
  });

  test('export table has a header, clubs, and a total for 2+ clubs', () {
    final one = statsTable([_club('A', marks: 4, pct: 75)]);
    expect(one.length, 2);
    expect(one[1][5], '75.0');
    expect(one[1][8], '');
    final two = statsTable([_club('A', swimmers: 2), _club('B', swimmers: 3)]);
    expect(two.length, 4);
    expect(two.last[0], 'All picked clubs');
    expect(two.last[1], '5');
  });

  test('range label', () {
    expect(
      rangeLabel(DateTime(2026, 1, 1), DateTime(2026, 11, 30)),
      '1 Jan 2026 to 30 Nov 2026',
    );
  });
}
