import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/improvement_rule.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

ImprovedSwim swim(int seed, int time, int distance, DateTime date) =>
    ImprovedSwim(
      event: SwimEvent('free', distance),
      course: 'lcm',
      meetName: 'Meet',
      date: date,
      seedCs: seed,
      timeCs: time,
      pointsX100: ImprovementRule.standard.pointsX100(seed, time, distance),
    );

void main() {
  test('points match the leaderboard rule', () {
    // 0.60 s dropped in a 50 = 0.60 / 0.5 = 1.20 pts.
    expect(ImprovementRule.standard.pointsX100(3050, 2990, 50), 120);
    // 2.00 s in a 200 = 1.00 pt.
    expect(ImprovementRule.standard.pointsX100(15000, 14800, 200), 100);
    // 1.00 s in a 1500 = 0.0666 -> 0.07.
    expect(ImprovementRule.standard.pointsX100(100000, 99900, 1500), 7);
    // 0.05 s in a 400 = 0.0125 -> 0.01.
    expect(ImprovementRule.standard.pointsX100(30005, 30000, 400), 1);
    // No seed, same or slower = 0.
    expect(ImprovementRule.standard.pointsX100(null, 2990, 50), 0);
    expect(ImprovementRule.standard.pointsX100(2990, 2990, 50), 0);
    expect(ImprovementRule.standard.pointsX100(2900, 2990, 50), 0);
  });

  test('total and top 3, best first, newest first on ties', () {
    final s = SeasonImprovement([
      swim(3050, 2990, 50, DateTime(2026, 3, 1)), // 1.20
      swim(7000, 6900, 100, DateTime(2026, 4, 1)), // 1.00
      swim(3000, 2900, 50, DateTime(2026, 5, 1)), // 2.00
      swim(7100, 7000, 100, DateTime(2026, 6, 1)), // 1.00, newer
      swim(2900, 3000, 50, DateTime(2026, 7, 1)), // slower: 0
    ]);
    expect(s.total, closeTo(5.20, 0.0001));
    expect(s.swims.length, 4);
    expect([for (final x in s.top()) x.pointsX100], [200, 120, 100]);
    expect(s.top()[2].date, DateTime(2026, 6, 1));
  });
}
