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
}
