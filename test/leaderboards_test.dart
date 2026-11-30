import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

void main() {
  test('reads a leaderboard line, with names hidden or not', () {
    final shown = LeaderboardRow.fromRow({
      'place': 1,
      'swimmer_id': 'a',
      'swimmer_name': 'Ana Lee',
      'group_name': 'Gold',
      'on_time': 37,
      'counted': 40,
      'percent': 92.5,
    });
    expect(shown.nameHidden, isFalse);
    expect(attendanceBoardLine(shown), 'On time 37 of 40');

    final hidden = LeaderboardRow.fromRow({
      'place': 2,
      'swimmer_id': null,
      'swimmer_name': null,
      'group_name': null,
      'points': 4.69,
      'meets': 2,
      'improved_swims': 1,
    });
    expect(hidden.nameHidden, isTrue);
    expect(improvementBoardLine(hidden), '2 meets · 1 faster swim');
  });

  test('formats percents and points', () {
    expect(formatPercent(100), '100%');
    expect(formatPercent(92.5), '92.5%');
    expect(formatPoints(4.69), '4.69 pts');
    expect(formatPoints(1), '1 pt');
    expect(formatPoints(10), '10 pts');
  });
}
